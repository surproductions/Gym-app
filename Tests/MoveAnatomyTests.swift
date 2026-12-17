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
        LibraryProbe.names.forEach { names.insert($0) }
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

    /// Nothing jumps: through every rep (and the loop back to the start of a looping move) each elbow, hand, knee and
    /// foot glides from pose to pose instead of flipping or snapping somewhere else in a frame.
    func testNoLimbJumpsMidMove() {
        var report: [String] = []
        var checked = 0
        for name in allNames {
            guard let m = ExerciseMoves.builtIn(named: name), m.frames.count > 1 else { continue }
            checked += 1
            let issues = MotionCheck.jumps(m)
            if !issues.isEmpty { report.append("\(name): " + issues.prefix(4).joined(separator: "; ")) }
        }
        print("MOTION checked \(checked) animations, \(report.count) with a limb that jumps")
        report.forEach { print("MOTION \($0)") }
        XCTAssertGreaterThan(checked, 40)
        XCTAssertTrue(report.isEmpty, "Limbs that jump:\n" + report.joined(separator: "\n"))
    }

    /// A barbell never goes through the head, torso or legs (pressing past the face, resting against the thighs),
    /// its plates never sink into the floor, and the head never goes through the floor.
    func testBarAndHeadStayOutOfTheBodyAndFloor() {
        var report: [String] = []
        var checked = 0
        for name in allNames {
            guard let m = ExerciseMoves.builtIn(named: name), m.frames.count > 0 else { continue }
            checked += 1
            let issues = ClearanceCheck.issues(m)
            if !issues.isEmpty { report.append("\(name): " + issues.prefix(4).joined(separator: "; ")) }
        }
        print("CLEARANCE checked \(checked) animations, \(report.count) with a bar or head through something")
        report.forEach { print("CLEARANCE \($0)") }
        XCTAssertGreaterThan(checked, 40)
        XCTAssertTrue(report.isEmpty, "Bar or head through something:\n" + report.joined(separator: "\n"))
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

/// The side-view joints of a pose, placed the way the figure draws them.
private struct Joints {
    let hip, shoulder, head, nearElbow, nearHand, farElbow, farHand, nearKnee, nearFoot, farKnee, farFoot: CGPoint

    init(_ p: Pose) {
        let r = p.lean * .pi / 180
        let up = CGVector(dx: sin(r), dy: -cos(r)), face = CGVector(dx: cos(r), dy: sin(r))
        let sh = FigureRenderer.add(p.hip, up, FigureRenderer.torso)
        // Lying face up, the 3D figure lifts the head onto what the back rests on.
        let lift = max(0, -face.dy) * 2
        hip = p.hip
        shoulder = sh
        head = CGPoint(x: sh.x + up.dx * 11.8 + face.dx * 0.6, y: sh.y + up.dy * 11.8 + face.dy * 0.6 - lift)
        let (ne, nh) = FigureRenderer.solve(p.na, root: sh, l1: FigureRenderer.upperArm, l2: FigureRenderer.foreArm * p.nearForearm, joint: .elbow)
        let (fe, fh) = FigureRenderer.solve(p.fa, root: sh, l1: FigureRenderer.upperArm, l2: FigureRenderer.foreArm * p.farForearm, joint: .elbow)
        let (nk, nf) = FigureRenderer.solve(p.nl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
        let (fk, ff) = FigureRenderer.solve(p.fl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
        nearElbow = ne; nearHand = nh; farElbow = fe; farHand = fh
        nearKnee = nk; nearFoot = nf; farKnee = fk; farFoot = ff
    }

    var limbs: [(String, CGPoint)] {
        [("near elbow", nearElbow), ("near hand", nearHand), ("far elbow", farElbow), ("far hand", farHand),
         ("near knee", nearKnee), ("near foot", nearFoot), ("far knee", farKnee), ("far foot", farFoot)]
    }

    /// The poses the app draws through the rep, `steps` apart between each two key poses the animation blends (and
    /// from the last back to the first in a looping move), labelled for reports. Each comes with which blend it's in.
    static func path(_ m: Move, steps: Int) -> [(label: String, blend: Int, pose: Pose)] {
        let n = m.frames.count
        guard n > 1 else { return m.frames.map { ("frame 1", 0, $0) } }
        var pairs = (0..<(n - 1)).map { ($0, $0 + 1) }
        if m.cycle { pairs.append((n - 1, 0)) }
        var out: [(label: String, blend: Int, pose: Pose)] = []
        for (b, (i, j)) in pairs.enumerated() {
            for k in 0...steps {
                let t = Double(k) / Double(steps)
                let label = k == 0 ? "frame \(i + 1)" : (k == steps ? "frame \(j + 1)" : "frames \(i + 1)-\(j + 1)")
                out.append((label, b, FigureRenderer.lerp(m.frames[i], m.frames[j], t)))
            }
        }
        return out
    }
}

/// Finds elbows, hands, knees and feet that jump: between two key poses each one should glide, but one that flips to
/// its other side, or a limb that changes from reaching for a point to fixed angles halfway, moves across the
/// screen in a single frame.
private enum MotionCheck {
    static func jumps(_ m: Move) -> [String] {
        var out: [String] = []
        var last: (blend: Int, joints: Joints)?
        for (label, blend, pose) in Joints.path(m, steps: 400) {
            let j = Joints(pose)
            if let last, last.blend == blend {
                // The whole body moving fast is fine, and so is a limb straightening quickly; a limb moving far more than the
                // body in one of 400 small steps isn't (a joint flipping sides or snapping to another way of being posed).
                let body = max(hypot(j.hip.x - last.joints.hip.x, j.hip.y - last.joints.hip.y),
                               hypot(j.shoulder.x - last.joints.shoulder.x, j.shoulder.y - last.joints.shoulder.y))
                for ((name, p), (_, q)) in zip(j.limbs, last.joints.limbs) {
                    let step = hypot(p.x - q.x, p.y - q.y)
                    if step - body > 1.5, !out.contains(where: { $0.hasPrefix(name + " ") }) {
                        out.append("\(name) jumps \(String(format: "%.0f", step)) in \(label)")
                    }
                }
            }
            last = (blend, j)
        }
        return out
    }
}

/// Names that reach every move in the library, including ones only a typed-in exercise name leads to.
enum LibraryProbe {
    static let names = [
        "Wall handstand", "Freestanding handstand", "Wall handstand shoulder taps", "Kick-up", "Pike hold", "Pike push-up",
        "Shoulder taps", "L-sit", "Tuck hold", "Dead hang", "Scapular pull-up", "Pistol squat", "Box pistol squat",
        "Bulgarian split squat", "Step-up", "Walking lunge", "Bodyweight lunge", "Leg press", "Goblet squat", "Back squat",
        "Air squat", "Leg curl", "Seated leg curl", "Leg extension", "Calf raise", "Hip thrust", "Glute bridge",
        "Good morning", "Cable pull-through", "Single-leg RDL", "Romanian deadlift", "Dumbbell RDL", "Deadlift",
        "Trap bar deadlift", "Push-up", "Incline push-up", "Decline push-up", "Diamond push-up", "Pseudo planche push-up",
        "Bench dip", "Dips", "Negative dips", "Skull crushers", "Floor press", "Dumbbell pullover", "Landmine press",
        "Incline barbell press", "Incline machine press", "Incline dumbbell press", "Close-grip bench press",
        "Machine chest press", "Cable fly", "Bench press", "Dumbbell bench press", "Chest fly", "Lat pulldown",
        "Single-arm pulldown", "Pull-up", "Negative pull-up", "Inverted row", "Upright row", "Face pull", "Rear delt fly",
        "Band pull-apart", "Y-T raise", "Chest-supported row", "Seated cable row", "One-arm dumbbell row", "Barbell row",
        "Lateral raise", "Cable lateral raise", "Arnold press", "Seated barbell press", "Machine shoulder press",
        "Overhead press", "Dumbbell shoulder press", "Preacher curl", "Dumbbell preacher curl", "Spider curl",
        "Incline curl", "Bayesian curl", "Cable curl", "EZ-bar curl", "Dumbbell curl", "Triceps pushdown",
        "Overhead triceps extension", "Cable overhead triceps extension", "Single-arm overhead triceps extension",
        "Side plank", "Plank", "Dead bug", "Hollow hold", "Ab wheel rollout", "Cable crunch", "Reverse crunch",
        "Decline sit-up", "Crunch", "Dragon flag", "Pallof press", "Side bend", "Toes-to-bar", "Captain's chair leg raise",
        "Lying leg raise", "Hanging knee raise", "Hanging leg raise", "Suitcase carry", "Farmer's carry", "Plate pinch hold",
        "Run", "Walk",
    ]
}

/// A barbell through the head, torso or legs, plates or the head through the floor (side view, middle lines with
/// each part's thickness, allowing a little contact).
private enum ClearanceCheck {
    static func issues(_ m: Move) -> [String] {
        var out: [String] = []
        func note(_ s: String) { if !out.contains(where: { $0.hasPrefix(String(s.prefix(while: { $0 != "(" }))) }) { out.append(s) } }
        for (label, _, p) in Joints.path(m, steps: 20) {
            let j = Joints(p)
            if j.head.y + 6.6 > 92 + 1.2 { note("head into the floor (\(label))") }
            guard p.gear == .barbell, !m.frontal else { continue }
            let bar = CGPoint(x: (j.nearHand.x + j.farHand.x) / 2, y: (j.nearHand.y + j.farHand.y) / 2)
            if bar.y + 8.5 > 92 + 0.8 { note("plates into the floor (\(label))") }
            let parts: [(String, CGPoint, CGPoint, CGFloat)] = [
                ("torso", j.hip, j.shoulder, 4.7), ("head", j.head, j.head, 6.6),
                ("near thigh", j.hip, j.nearKnee, 4.6), ("far thigh", j.hip, j.farKnee, 4.6),
                ("near shin", j.nearKnee, j.nearFoot, 3.4), ("far shin", j.farKnee, j.farFoot, 3.4),
            ]
            for (name, a, b, r) in parts where r + 0.8 - distance(bar, a, b) > 1.2 {
                note("bar into the \(name) (\(label))")
            }
        }
        return out
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x, aby = b.y - a.y
        let len2 = abx * abx + aby * aby
        let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / len2))
        return hypot(p.x - (a.x + abx * t), p.y - (a.y + aby * t))
    }
}

/// Measures how far each body part's middle line goes into the move's benches, boxes, inclines and pads, in the
/// side view, with how far to the side each part and support is (arms at the shoulders, legs at the hips).
private enum SupportCheck {
    static func issues(_ m: Move) -> [String] {
        var out: [String] = []
        // Each key pose and ten steps between each two (a part can cut a corner between poses that are both clear).
        for (label, _, p) in Joints.path(m, steps: 10) {
            let j = Joints(p)
            let (sh, head) = (j.shoulder, j.head)
            let (ne, nh, fe, fh) = (j.nearElbow, j.nearHand, j.farElbow, j.farHand)
            let (nk, nf, fk, ff) = (j.nearKnee, j.nearFoot, j.farKnee, j.farFoot)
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
