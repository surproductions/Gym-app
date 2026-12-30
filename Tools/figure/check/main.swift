import Dispatch
import Foundation

// Moves the figure through every exercise, frame by frame, and reports anything a real body or gym couldn't do: a body
// part inside a bench, a bar or cable inside the body, a hand that lets go, a joint bent too far, a sudden jump, nothing
// under the feet. Then the same for a lot of movements written down the way Claude does for exercises of your own, and a
// few wrong ones that have to be turned down.
// Run it with Tools/figure/check.sh (on a Mac, or on Linux with Swift). Words after that pick exercises by name.

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count > 1, let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[0])), let body = FigureBody(data) else {
    print("FIGURE can't read the body")
    exit(1)
}
struct Sketches: Decodable {
    struct Named: Decodable { let name: String; let spec: MoveSpec }
    let fine: [Named], wrong: [Named]
}
guard let text = try? Data(contentsOf: URL(fileURLWithPath: arguments[1])), let sketches = try? JSONDecoder().decode(Sketches.self, from: text) else {
    print("FIGURE can't read the sketches")
    exit(1)
}
FigureBody.current = body
let checks = FigureChecks(body), words = arguments.dropFirst(2)
func picked(_ name: String) -> Bool { words.isEmpty || words.contains { name.contains($0) } }

struct Job { let name: String; let look: () -> [String] }
func findings(_ move: FigMove?) -> [String] {
    guard let move else { return ["no movement"] }
    // Close together: a foot that grazes a box in a jump is there for a thirtieth of a second.
    return checks.check(move, frames: max(24, Int(move.seconds * 30))).findings.prefix(6).map { "\($0.what) (\(String(format: "%.1f", $0.amount)) at \(String(format: "%.2f", $0.time)) s)" }
}
/// Hands that hold or lean on something: how far the wrist bends, against what a wrist can do.
func wrists(_ move: FigMove?) -> [String] {
    guard let move else { return [] }
    var side: (Float, Float) = (0, 0), back: (Float, Float) = (0, 0)
    for k in 0..<30 {
        let t = move.seconds * Float(k) / 30, pose = move.pose(t), st = move.state(body, at: Double(t))
        for s in 0..<2 where (s == 0 ? pose.armL : pose.armR).mode != .angles {
            let hand = st.turn[Bone.side(s) + Bone.hand], frame = body.sides[s]
            let fore = (st.joint[Bone.side(s) + Bone.hand] - st.joint[Bone.side(s) + Bone.foreArm1]).unit
            let aside = deg(asin(max(-1, min(1, -fore.dot(hand * frame.thumb))))), bent = deg(atan2(fore.dot(hand * frame.palm), fore.dot(hand * frame.fingers)))
            side = (min(side.0, aside), max(side.1, aside)); back = (min(back.0, bent), max(back.1, bent))
        }
    }
    var out: [String] = []
    if side.0 < -39 || side.1 > 33 { out.append("a wrist bends sideways too far (\(Int(side.0)) to \(Int(side.1)))") }
    if back.0 < -78 || back.1 > 106 { out.append("a wrist bends too far (\(Int(back.0)) to \(Int(back.1)))") }
    return out
}
let library = FigLibrary.ids.filter(picked).map { id in Job(name: id) { let m = FigLibrary.move(id); return findings(m) + wrists(m) } }
let fine = sketches.fine.filter { picked($0.name) }.map { s in Job(name: "sketch of \(s.name)") { let m = s.spec.move(id: s.name); return findings(m) + wrists(m) } }
let wrong = sketches.wrong.filter { picked($0.name) }.map { s in Job(name: "wrong sketch, \(s.name)") { s.spec.faults().isEmpty ? ["nobody noticed"] : [] } }
let jobs = library + fine + wrong

var reports = [String?](repeating: nil, count: jobs.count)
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
    let found = jobs[i].look()
    guard !found.isEmpty else { return }
    lock.lock()
    reports[i] = "\(jobs[i].name): \(found.joined(separator: "; "))"
    lock.unlock()
}
let bad = reports.compactMap { $0 }
bad.forEach { print("FIGURE \($0)") }
print("FIGURE checked \(library.count) animations and \(fine.count + wrong.count) sketches frame by frame, \(bad.count) with something wrong")
exit(bad.isEmpty && !jobs.isEmpty ? 0 : 1)
