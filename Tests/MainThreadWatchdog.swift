import Darwin
import Foundation

/// Records where the main thread is while it's stuck, so a stall seen in CI says what the app was doing instead of
/// only how long it took.
///
/// A background thread pings the main thread every 50 ms. Once the main thread hasn't answered for 0.4 s, it stops
/// the main thread for a few microseconds, copies its call stack, lets it go again, and repeats that every 0.2 s until
/// the main thread answers. `samples(from:to:)` returns the stacks taken in a window of time, and `lines(_:)` turns
/// one into readable lines.
final class MainThreadWatchdog: @unchecked Sendable {
    struct Sample {
        let at: Date
        let frames: [UInt]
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
                    print("STALL hang: the main thread hasn't responded for 20 s. It's here:")
                    Self.lines(latest).forEach { print("STALL   \($0)") }
                }
                guard now.timeIntervalSince(sent) > 0.4, now.timeIntervalSince(lastSample) >= 0.2 else { continue }
                lastSample = now
                let n = Self.capture(port: port, low: stackLow, high: stackHigh, state: state, into: frames,
                                     capacity: capacity)
                guard n > 0 else { continue }
                let sample = Sample(at: now, frames: Array(UnsafeBufferPointer(start: frames, count: n)))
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

    /// A sample as readable lines, innermost first: the first `top` frames, then only the app's and tests' own frames
    /// below them (SwiftUI stacks run hundreds deep), then the outermost few.
    static func lines(_ s: Sample, top: Int = 40) -> [String] {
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
