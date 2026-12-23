import Dispatch
import Foundation

// Moves the figure through every exercise, frame by frame, and reports anything a real body or gym couldn't do: a body
// part inside a bench, a bar or cable inside the body, a hand that lets go, a joint bent too far, a sudden jump.
// Run it with Tools/figure/check.sh (on a Mac, or on Linux with Swift). Words after that pick exercises by name.

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
guard let file = arguments.first, let data = try? Data(contentsOf: URL(fileURLWithPath: file)), let body = FigureBody(data) else {
    print("FIGURE can't read the body")
    exit(1)
}
FigureBody.current = body
let checks = FigureChecks(body), words = arguments.dropFirst()

struct Job { let name: String; let move: FigMove }
var jobs = FigLibrary.ids.compactMap { id in FigLibrary.move(id).map { Job(name: id, move: $0) } }
if !words.isEmpty { jobs = jobs.filter { j in words.contains { j.name.contains($0) } } }

var reports = [String?](repeating: nil, count: jobs.count)
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
    let found = checks.check(jobs[i].move).findings
    guard !found.isEmpty else { return }
    let text = found.prefix(6).map { "\($0.what) (\(String(format: "%.1f", $0.amount)) at \(String(format: "%.2f", $0.time)) s)" }.joined(separator: "; ")
    lock.lock()
    reports[i] = "\(jobs[i].name): \(text)"
    lock.unlock()
}
let bad = reports.compactMap { $0 }
bad.forEach { print("FIGURE \($0)") }
print("FIGURE checked \(jobs.count) animations frame by frame, \(bad.count) with something wrong")
exit(bad.isEmpty && !jobs.isEmpty ? 0 : 1)
