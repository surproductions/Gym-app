import Darwin
import Foundation

/// Records where the main thread is while it's stuck, so a stall seen in CI says what the app was doing instead of
/// only how long it took.
///
/// A background thread pings the main thread every 50 ms. Once the main thread hasn't answered for 0.4 s, it stops
/// the main thread for a few microseconds, copies its call stack, lets it go again, and repeats that every 0.2 s until
/// the main thread answers. `samples(from:to:)` returns the stacks taken in a window of time, `lines(_:)` turns one into
/// readable lines, and `waitForDisk(_:)` adds up the time iOS spent waiting for the machine's disk.
final class MainThreadWatchdog: @unchecked Sendable {
    struct Sample {
        let at: Date
        let frames: [UInt]
        /// The main thread wasn't computing: the kernel held it until something was read from the disk.
        let held: Bool
    }

    /// Starts watching. Call it on the main thread: the first call decides which thread is watched.
    static func start() {
        _ = shared
    }

    /// The stacks taken while the main thread was stuck between `from` and `to`, oldest first.
    static func samples(from: Date, to: Date) -> [Sample] {
        guard let w = shared else { return [] }
        w.lock.lock()
        defer { w.lock.unlock() }
        return w.taken.filter { $0.at >= from && $0.at <= to }
    }

    private static let shared: MainThreadWatchdog? = Thread.isMainThread ? MainThreadWatchdog() : nil

    private let lock = NSLock()
    private var taken: [Sample] = []
    private let port: mach_port_t
    private let stackLow: UInt
    private let stackHigh: UInt

    private init() {
        port = mach_thread_self()
        let me = pthread_self()
        stackHigh = UInt(bitPattern: pthread_get_stackaddr_np(me))
        stackLow = stackHigh - UInt(pthread_get_stacksize_np(me))
        let thread = Thread { [self] in watch() }
        thread.name = "MainThreadWatchdog"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func watch() {
        let capacity = 192
        let frames = UnsafeMutablePointer<UInt>.allocate(capacity: capacity)
        let state = UnsafeMutablePointer<natural_t>.allocate(capacity: 96)
        while true {
            let answer = Answer()
            let sent = Date()
            DispatchQueue.main.async { answer.mark() }
            var lastSample = Date.distantPast
            var latest: Sample?
            var reportedHang = false
            while !answer.marked {
                Thread.sleep(forTimeInterval: 0.02)
                let now = Date()
                // A hang never reaches the test's own report, so say where the main thread is stuck from here.
                if !reportedHang, now.timeIntervalSince(sent) > 20, let latest {
                    reportedHang = true
                    print((["STALL hang: the main thread hasn't responded for 20 s. It's here:"]
                           + Self.lines(latest).map { "STALL   \($0)" }).joined(separator: "\n"))
                }
                guard now.timeIntervalSince(sent) > 0.4, now.timeIntervalSince(lastSample) >= 0.2 else { continue }
                lastSample = now
                let held = Self.isHeld(port)
                let n = Self.capture(port: port, low: stackLow, high: stackHigh, state: state, into: frames,
                                     capacity: capacity)
                guard n > 0 else { continue }
                let sample = Sample(at: now, frames: Array(UnsafeBufferPointer(start: frames, count: n)), held: held)
                latest = sample
                lock.lock()
                taken.append(sample)
                if taken.count > 3000 { taken.removeFirst(1000) }
                lock.unlock()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    /// Copies the main thread's return addresses into `buffer`, innermost first. Between stopping and restarting the
    /// thread this allocates nothing and takes no locks: the stopped thread might be holding them.
    private static func capture(port: mach_port_t, low: UInt, high: UInt, state: UnsafeMutablePointer<natural_t>,
                                into buffer: UnsafeMutablePointer<UInt>, capacity: Int) -> Int {
        #if arch(arm64)
        let flavor: thread_state_flavor_t = 6          // ARM_THREAD_STATE64
        var count: mach_msg_type_number_t = 68         // ARM_THREAD_STATE64_COUNT
        let fpWord = 29, lrWord = 30, pcWord = 32      // x0-x28, fp, lr, sp, pc
        #else
        let flavor: thread_state_flavor_t = 4          // x86_THREAD_STATE64
        var count: mach_msg_type_number_t = 42         // x86_THREAD_STATE64_COUNT
        let fpWord = 6, lrWord = -1, pcWord = 16       // rax rbx rcx rdx rdi rsi rbp rsp r8-r15 rip
        #endif
        let mask: UInt = 0x0000_FFFF_FFFF_FFFF
        guard thread_suspend(port) == KERN_SUCCESS else { return 0 }
        defer { _ = thread_resume(port) }
        guard thread_get_state(port, flavor, state, &count) == KERN_SUCCESS else { return 0 }
        let regs = UnsafeRawPointer(state)
        var n = 0
        buffer[n] = regs.load(fromByteOffset: pcWord * 8, as: UInt.self) & mask
        n += 1
        if lrWord >= 0 {
            let lr = regs.load(fromByteOffset: lrWord * 8, as: UInt.self) & mask
            if lr != 0 {
                buffer[n] = lr
                n += 1
            }
        }
        var fp = regs.load(fromByteOffset: fpWord * 8, as: UInt.self)
        while n < capacity, fp >= low, fp &+ 16 <= high, fp & 7 == 0, let frame = UnsafeRawPointer(bitPattern: fp) {
            let next = frame.load(as: UInt.self)
            let ret = frame.load(fromByteOffset: 8, as: UInt.self) & mask
            if ret == 0 { break }
            buffer[n] = ret
            n += 1
            if next <= fp { break }
            fp = next
        }
        return n
    }

    /// Whether the thread sits in a wait nothing can break off. In an app that's the disk: a read or write in progress,
    /// or part of a file being brought into memory. (Waiting for a lock, another thread or a message doesn't count.)
    private static func isHeld(_ port: mach_port_t) -> Bool {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS && info.run_state == TH_STATE_UNINTERRUPTIBLE
    }

    /// How long iOS itself was waiting for the disk while the main thread didn't respond, for example for a symbol from
    /// its own catalog. That's normally a few thousandths of a second; in one CI run the machine's disk took eight
    /// seconds over it, on a screen that opens at once in every other run. When the app's code or its database is what
    /// asked for the file, it isn't counted here: that is the app stalling.
    static func waitForDisk(_ samples: [Sample]) -> TimeInterval {
        var total: TimeInterval = 0
        var last: Sample?
        for s in samples {
            let waits = s.held && !isOurs(s)
            if waits, let last { total += min(0.3, s.at.timeIntervalSince(last.at)) }
            last = waits ? s : nil
        }
        return total
    }

    /// Whether the app's own code or its database is at work in this sample (above the test that's running it).
    private static func isOurs(_ s: Sample) -> Bool {
        for (i, addr) in s.frames.enumerated() {
            var info = Dl_info()
            guard let p = UnsafeRawPointer(bitPattern: i == 0 ? addr : addr &- 1), dladdr(p, &info) != 0,
                  let path = info.dli_fname else { continue }
            let image = (String(cString: path) as NSString).lastPathComponent
            if image == "GymLogTests" { return false }
            if image.hasPrefix("GymLog") || ["SwiftData", "CoreData", "libsqlite3.dylib"].contains(image) { return true }
        }
        return false
    }

    /// A sample as readable lines, innermost first: the first `top` frames, then only the app's and tests' own frames
    /// below them (SwiftUI stacks run hundreds deep), then the outermost few.
    static func lines(_ s: Sample, top: Int = 26) -> [String] {
        var out: [String] = []
        for (i, addr) in s.frames.enumerated() {
            let name = symbol(i == 0 ? addr : addr &- 1)
            if i < top || i >= s.frames.count - 4 || name.hasPrefix("GymLog") {
                out.append("#\(i) \(name)")
            } else if out.last != "…" {
                out.append("…")
            }
        }
        return out
    }

    private static func symbol(_ addr: UInt) -> String {
        var info = Dl_info()
        guard let p = UnsafeRawPointer(bitPattern: addr), dladdr(p, &info) != 0 else {
            return "0x" + String(addr, radix: 16)
        }
        let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
        if let s = info.dli_sname, let start = info.dli_saddr {
            var name = demangled(String(cString: s))
            if name.count > 240 { name = String(name.prefix(240)) + "…" }
            return "\(image)  \(name) + \(addr &- UInt(bitPattern: start))"
        }
        let base = info.dli_fbase.map { UInt(bitPattern: $0) } ?? 0
        return "\(image) + 0x" + String(addr &- base, radix: 16)
    }

    private static func demangled(_ raw: String) -> String {
        let name = raw.hasPrefix("_$s") ? String(raw.dropFirst()) : raw
        guard name.hasPrefix("$s") || name.hasPrefix("$S") else { return name }
        return name.withCString { p -> String in
            guard let out = swiftDemangle(p, strlen(p), nil, nil, 0) else { return name }
            defer { free(out) }
            return String(cString: out)
        }
    }

    /// The main thread answering a ping.
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func mark() {
            lock.lock()
            done = true
            lock.unlock()
        }
        var marked: Bool {
            lock.lock()
            defer { lock.unlock() }
            return done
        }
    }
}

@_silgen_name("swift_demangle")
private func swiftDemangle(_ mangledName: UnsafePointer<CChar>?, _ mangledNameLength: Int,
                           _ outputBuffer: UnsafeMutablePointer<CChar>?, _ outputBufferSize: UnsafeMutablePointer<Int>?,
                           _ flags: UInt32) -> UnsafeMutablePointer<CChar>?
