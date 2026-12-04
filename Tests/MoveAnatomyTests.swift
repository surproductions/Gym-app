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
