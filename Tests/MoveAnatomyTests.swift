import XCTest
@testable import GymLog

/// Every exercise animation must move like a real body: elbows and knees bend only their natural way and within
/// range, hands and feet can reach where they're asked to go, and nothing sinks through the floor.
final class MoveAnatomyTests: XCTestCase {

    /// Every exercise name the app ships with: all plans, suggested swaps, travel and calisthenics moves.
    private var allNames: [String] {
        var names = Set<String>()
        for d in ProgramStore.defaultDays { d.exercises.forEach { names.insert($0.name) } }
        for p in PlanLibrary.all { p.days.forEach { $0.exercises.forEach { names.insert($0.name) } } }
        for list in ProgramStore.suggestedSwaps.values { list.forEach { names.insert($0) } }
        TravelCatalog.all.forEach { names.insert($0.name) }
        for t in Calisthenics.tracks { t.steps.forEach { names.insert($0.name) } }
        return names.sorted()
    }

    func testEveryBuiltInAnimationMovesNaturally() {
        var report: [String] = []
        var checked = 0
        for name in allNames {
            guard let m = ExerciseMoves.builtIn(named: name) else { continue }
            checked += 1
            let issues = MoveCheck.issues(m)
            if !issues.isEmpty { report.append("\(name): " + issues.prefix(4).joined(separator: "; ")) }
        }
        print("ANATOMY checked \(checked) animations, \(report.count) with problems")
        report.forEach { print("ANATOMY \($0)") }
        XCTAssertGreaterThan(checked, 40)
        XCTAssertTrue(report.isEmpty, "Unnatural movement:\n" + report.joined(separator: "\n"))
    }

    /// Nothing goes into what the body rests on: the middle line of the torso, head, arms and legs stays out of every
    /// bench, box, incline and pad (allowing half a unit), at each key pose and halfway between. Sinking into the
    /// padding a little is fine (the 3D figure draws a resting part on top of its support); going through isn't.
    func testNoBodyPartGoesIntoWhatItRestsOn() {
        var report: [String] = []
        var checked = 0
        for name in allNames {
            guard let m = ExerciseMoves.builtIn(named: name), !m.frames.isEmpty, !m.props.isEmpty else { continue }
            checked += 1
            let issues = SupportCheck.issues(m)
            if !issues.isEmpty { report.append("\(name): " + issues.prefix(4).joined(separator: "; ")) }
        }
        print("SUPPORT checked \(checked) animations with equipment, \(report.count) with a body part inside it")
        report.forEach { print("SUPPORT \($0)") }
        XCTAssertGreaterThan(checked, 20)
        XCTAssertTrue(report.isEmpty, "Body inside its equipment:\n" + report.joined(separator: "\n"))
    }

    func testPullUpHandsStayOnTheBarAndChinClearsIt() {
        let m = ExerciseMoves.pullUp()
        guard case .pullBar(let bar) = m.props.first else { return XCTFail("No bar") }
        for p in m.frames {
            guard case .ik(let hand, _) = p.na else { return XCTFail("Hands should hold the bar") }
            XCTAssertEqual(hand, bar)
        }
        let top = m.frames.last!
        let head = top.hip.y - 26 - 10.5
        XCTAssertLessThan(head, bar.y, "Chin should clear the bar at the top")
    }

    func testRepairFlipsBackwardKneesAndElbows() {
        let bad = ExerciseMoves.P(60, 54, 0, arm: .fk(0, -60), leg: .fk(90, 170))
        let fixed = ExerciseMoves.repaired(Move(frames: [bad, bad]))
        XCTAssertFalse(MoveCheck.issues(Move(frames: [bad, bad])).isEmpty)
        XCTAssertTrue(MoveCheck.issues(fixed).isEmpty, MoveCheck.issues(fixed).joined(separator: "; "))
    }

    func testSolverNeverBendsAKneeBackwards() {
        // A foot point behind the hip used to make the knee point backwards.
        let p = ExerciseMoves.P(60, 46, 0, arm: .fk(0, 0), leg: .ik(CGPoint(x: 52, y: 82), CGVector(dx: -10, dy: 0)))
        let (knee, foot) = FigureRenderer.solve(p.nl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
        XCTAssertEqual(FigureRenderer.violation(FigureRenderer.bendAngle(root: p.hip, joint: knee, end: foot), .knee), 0)
        XCTAssertGreaterThan(knee.x, min(p.hip.x, foot.x), "Knee should be in front")
    }
}

/// Measures how far each body part's middle line goes into the move's benches, boxes, inclines and pads, in the
/// side view, with how far to the side each part and support is (arms at the shoulders, legs at the hips).
private enum SupportCheck {
    static func issues(_ m: Move) -> [String] {
        var out: [String] = []
        var poses: [(String, Pose)] = []
        for i in m.frames.indices {
            poses.append(("frame \(i + 1)", m.frames[i]))
            if i + 1 < m.frames.count { poses.append(("frames \(i + 1)-\(i + 2)", FigureRenderer.lerp(m.frames[i], m.frames[i + 1], 0.5))) }
        }
        for (label, p) in poses {
            let r = p.lean * .pi / 180
            let up = CGVector(dx: sin(r), dy: -cos(r)), face = CGVector(dx: cos(r), dy: sin(r))
            let sh = FigureRenderer.add(p.hip, up, FigureRenderer.torso)
            // Lying face up, the 3D figure lifts the head onto what the back rests on.
            let lift = max(0, -face.dy) * 2
            let head = CGPoint(x: sh.x + up.dx * 11.8 + face.dx * 0.6, y: sh.y + up.dy * 11.8 + face.dy * 0.6 - lift)
            let (ne, nh) = FigureRenderer.solve(p.na, root: sh, l1: FigureRenderer.upperArm, l2: FigureRenderer.foreArm * p.nearForearm, joint: .elbow)
            let (fe, fh) = FigureRenderer.solve(p.fa, root: sh, l1: FigureRenderer.upperArm, l2: FigureRenderer.foreArm * p.farForearm, joint: .elbow)
            let (nk, nf) = FigureRenderer.solve(p.nl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
            let (fk, ff) = FigureRenderer.solve(p.fl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
            // Name, from, to, and where across the body (negative the near side).
            let parts: [(String, CGPoint, CGPoint, CGFloat)] = [
                ("torso", p.hip, sh, 0), ("head", head, head, 0),
                ("near upper arm", sh, ne, -6.6), ("near forearm", ne, nh, -6.6), ("far upper arm", sh, fe, 6.6), ("far forearm", fe, fh, 6.6),
                ("near thigh", p.hip, nk, -4.4), ("near shin", nk, nf, -4.4), ("far thigh", p.hip, fk, 4.4), ("far shin", fk, ff, 4.4),
            ]
            for prop in m.props {
                for (name, a, b, lateral) in parts {
                    let d: CGFloat
                    switch prop {
                    case .bench(let x0, let x1, let y):
                        if abs(lateral - m.benchSide) >= 6.5 { continue }
                        d = deepest(a, b) { -signed($0, CGRect(x: x0, y: y, width: x1 - x0, height: 3.6)) }
                    case .box(let rect):
                        if abs(lateral) >= 9 { continue }
                        d = deepest(a, b) { -signed($0, rect) }
                    case .incline(let c, let e):
                        if abs(lateral) >= 6.5 { continue }
                        d = deepest(a, b) { 1.7 - distance($0, c, e) }
                    case .pad(let c, let e):
                        if abs(lateral) >= 4.5 { continue }
                        d = deepest(a, b) { 1.7 - distance($0, c, e) }
                    default:
                        continue
                    }
                    if d > 0.5 {
                        let note = "\(name) \(String(format: "%.1f", d)) into the \(kind(prop)) in \(label)"
                        if !out.contains(where: { $0.hasPrefix("\(name) ") && $0.contains(kind(prop)) }) { out.append(note) }
                    }
                }
            }
        }
        return out
    }

    private static func kind(_ p: Prop) -> String {
        switch p {
        case .bench: return "bench"
        case .box: return "box"
        case .incline: return "incline"
        case .pad: return "pad"
        default: return "equipment"
        }
    }

    /// The most a measure reaches along a body part's middle line (sampled).
    private static func deepest(_ a: CGPoint, _ b: CGPoint, _ f: (CGPoint) -> CGFloat) -> CGFloat {
        (0...40).map { i -> CGFloat in
            let t = CGFloat(i) / 40
            return f(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }.max() ?? 0
    }

    /// Distance from a rectangle's outline: positive outside, negative inside.
    private static func signed(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        if dx == 0 && dy == 0 { return -min(p.x - r.minX, r.maxX - p.x, p.y - r.minY, r.maxY - p.y) }
        return hypot(dx, dy)
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x, aby = b.y - a.y
        let len2 = abx * abx + aby * aby
        let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / len2))
        return hypot(p.x - (a.x + abx * t), p.y - (a.y + aby * t))
    }
}
