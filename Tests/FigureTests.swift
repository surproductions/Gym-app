import SwiftUI
import UIKit
import XCTest
@testable import GymLog

/// The 3D figure: every exercise in the app has its own animation that moves like a person, with the right muscles lit
/// up, and it's drawn without anything flashing. (Tools/figure/check.sh goes through the same animations in much finer
/// steps; the "test" job runs that too.)
final class FigureTests: XCTestCase {

    // MARK: Names

    func testEveryExerciseInTheAppHasItsOwnAnimation() {
        let all = LibraryProbe.exercises
        let missing = all.filter { FigLibrary.id(exercise: $0.id, name: $0.name).flatMap(FigLibrary.move) == nil }
        print("FIGURE \(all.count) exercise names, \(FigLibrary.ids.count) animations, \(missing.count) names without one")
        XCTAssertGreaterThan(all.count, 180)
        XCTAssertTrue(missing.isEmpty, "No animation for: " + missing.map(\.name).joined(separator: ", "))
    }

    func testNamesLeadToTheRightAnimation() {
        let expected = [
            "Bench press (or DB press)": "bench press", "Smith machine bench press": "bench press", "DB bench": "dumbbell bench press",
            "Incline Barbell Bench Press": "incline barbell press", "Lat pulldown (wide grip)": "lat pulldown", "Pull ups": "pull-up",
            "Band-assisted pull-up": "assisted pull-up", "Weighted chin-ups": "weighted chin-up", "Kettlebell goblet squat": "goblet squat",
            "Air squat": "bodyweight squat", "Romanian deadlift": "romanian deadlift", "Conventional deadlift": "deadlift",
            "Seated cable row": "seated cable row", "One-arm DB row": "one-arm dumbbell row", "Rope pushdown": "triceps pushdown",
            "EZ-bar curl": "barbell curl", "Hammer curls": "hammer curl", "Rear delt flyes": "rear delt fly", "Pec deck": "pec deck",
            "Treadmill run": "run", "Incline walk": "walk", "Diamond push-ups": "close-grip push-up", "Knee raises": "hanging knee raise",
        ]
        for (name, id) in expected { XCTAssertEqual(FigLibrary.id(named: name), id, name) }
        XCTAssertNil(FigLibrary.id(named: "Zercher carousel"), "An unknown exercise doesn't borrow another one's animation")
    }

    func testMusclesWorked() {
        let expected: [String: [Muscle]] = [
            "Standing calf raise": [.calves], "Leg press": [.quads, .glutes], "Leg extension": [.quads], "Lying leg curl": [.hamstrings],
            "Bench press": [.chest, .triceps, .shoulders], "Lat pulldown": [.back, .biceps], "Overhead triceps extension": [.triceps],
            "Lateral raise": [.shoulders], "Barbell curl": [.biceps], "Hip thrust": [.glutes, .hamstrings], "Plank": [.core],
        ]
        for (name, muscles) in expected { XCTAssertEqual(Muscle.guess(id: "", name: name), muscles, name) }
        for id in FigLibrary.ids { XCTAssertFalse(FigLibrary.entry(id)?.muscles.isEmpty ?? true, "\(id) says nothing about its muscles") }
    }

    /// The same exercise shows the way it's set up: with a machine's help, with weight added, without weights.
    func testAnimationsFollowHowAnExerciseIsLoaded() {
        let pull = Exercise(id: "pullup", name: "Pull-ups", sets: 3, reps: "6–10", weighted: false, rest: 120, step: 5)
        XCTAssertEqual(pull.with(load: .assisted).animation.id, "assisted pull-up")
        XCTAssertEqual(pull.with(load: .added).animation.id, "weighted pull-up")
        XCTAssertEqual(pull.animation.id, "pull-up")
        var lunge = Exercise(id: "x", name: "Walking lunge", sets: 3, reps: "10", weighted: false, rest: 90, step: 5)
        XCTAssertEqual(lunge.animation.id, "bodyweight lunge")
        lunge.weighted = true
        XCTAssertEqual(lunge.animation.id, "dumbbell lunge")
    }

    // MARK: Movement

    /// Nothing goes through a bench, a bar, a cable or the body itself, hands and feet stay on what they hold or stand
    /// on, joints stay in their natural range and nothing jumps.
    func testEveryAnimationMovesLikeAPerson() throws {
        let body = try XCTUnwrap(FigureBody.current, "The figure's body isn't in the app")
        let checks = FigureChecks(body), ids = FigLibrary.ids, lock = NSLock()
        var report: [String] = []
        DispatchQueue.concurrentPerform(iterations: ids.count) { i in
            guard let move = FigLibrary.move(ids[i]) else { return }
            let found = checks.check(move, frames: 3).findings
            guard !found.isEmpty else { return }
            lock.lock()
            report.append("\(ids[i]): " + found.prefix(4).map { "\($0.what) \(String(format: "%.1f", $0.amount))" }.joined(separator: "; "))
            lock.unlock()
        }
        report.sorted().forEach { print("FIGURE \($0)") }
        XCTAssertGreaterThan(ids.count, 120)
        XCTAssertTrue(report.isEmpty, "Unnatural movement:\n" + report.sorted().joined(separator: "\n"))
    }

    // MARK: Pictures

    /// Every animation gives a picture with a person in it.
    func testEveryAnimationIsDrawn() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn")
        let start = Date()
        var empty: [String] = []
        for id in FigLibrary.ids {
            guard let move = FigLibrary.move(id) else { continue }
            let film = try XCTUnwrap(Film(move, artist, at: [Double(move.best)], size: 96), id)
            let share = film.solid(0)
            if share < 0.03 || share > 0.8 { empty.append("\(id) (\(Int(share * 100))% covered)") }
        }
        print("FIGURE drew \(FigLibrary.ids.count) exercises in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        XCTAssertTrue(empty.isEmpty, "Nothing to see for: " + empty.joined(separator: ", "))
    }

    /// Colors never flash. Through a whole repetition, 60 pictures a second with the camera turning like in the app,
    /// no spot changes for just one picture and then goes back.
    func testColorsDoNotFlash() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn")
        for id in ["bench press", "lat pulldown", "barbell squat", "cable fly", "leg press", "seated cable row"] {
            let move = try XCTUnwrap(FigLibrary.move(id), id)
            let count = Int(move.seconds * 60)
            let film = try XCTUnwrap(Film(move, artist, at: (0..<count).map { Double($0) / 60 }, size: 120, turning: 12), id)
            var worst: (share: Double, at: Int) = (0, 0)
            for k in 1..<(count - 1) {
                let share = film.flashing(k)
                if share > worst.share { worst = (share, k) }
            }
            print("FIGURE \(id): at most \(String(format: "%.2f", worst.share * 100))% of the figure changes for a single picture")
            XCTAssertLessThan(worst.share, 0.01, "\(id) flashes \(String(format: "%.2f", Double(worst.at) / 60)) s in")
        }
    }

    // MARK: Animations Claude makes

    /// Every example in the prompt is one the app itself can show.
    func testExamplesForClaudeWork() throws {
        let prompt = AIAnimator.prompt(for: Exercise.custom(name: "Zercher carousel"))
        let body = try XCTUnwrap(FigureBody.current), checks = FigureChecks(body)
        let from = try XCTUnwrap(prompt.range(of: "EXAMPLES"))
        var count = 0
        for line in prompt[from.upperBound...].split(separator: "\n") {
            guard let open = line.firstIndex(of: "{"), let close = line.lastIndex(of: "}") else { continue }
            let name = String(line[..<open])
            let spec = try JSONDecoder().decode(MoveSpec.self, from: Data(line[open...close].utf8))
            XCTAssertEqual(spec.problems, [], name)
            XCTAssertFalse(spec.muscleGroups.isEmpty, name)
            let move = try XCTUnwrap(spec.move(id: name), name)
            XCTAssertEqual(checks.check(move, frames: 3).findings.map(\.what), [], name)
            count += 1
        }
        XCTAssertGreaterThan(count, 5)
        for id in FigLibrary.ids { XCTAssertTrue(prompt.contains(id), "\(id) isn't offered to Claude") }
    }

    func testClaudeCanPointAtAnAnimation() throws {
        func spec(_ json: String) throws -> MoveSpec { try JSONDecoder().decode(MoveSpec.self, from: Data(json.utf8)) }
        let paused = try spec(#"{"like":"Bench press","muscles":["Chest"]}"#)
        XCTAssertEqual(paused.move(id: "x")?.id, "bench press")
        XCTAssertEqual(paused.muscleGroups, [.chest])
        XCTAssertEqual(try spec(#"{"like":"calf raise"}"#).muscleGroups, [.calves], "its muscles come with it")
        XCTAssertFalse(try spec(#"{"like":"a thing nobody does"}"#).isReadable)
        XCTAssertFalse(try spec(#"{"muscles":["Chest"]}"#).isReadable)
        // An elbow and a knee that bend backwards are named, so Claude can put them right.
        let wrong = try spec(#"{"frames":[{"hip":[60,54],"lean":0,"arm":{"angles":[0,-60]},"leg":{"angles":[0,40]}},{"hip":[60,54],"lean":0,"arm":{"angles":[0,-80]},"leg":{"angles":[0,40]}}]}"#)
        XCTAssertTrue(wrong.problems.contains { $0.contains("elbow bends backwards") }, "\(wrong.problems)")
        XCTAssertTrue(wrong.problems.contains { $0.contains("knee bends backwards") }, "\(wrong.problems)")
    }
}

/// A strip of pictures of one exercise, to look at pixel by pixel.
final class Film {
    private let data: CFData, stride: Int, size: Int, columns: Int
    let image: CGImage

    /// - Parameter turning: how many degrees a second the camera turns.
    init?(_ move: FigMove, _ artist: FigureArtist, at times: [Double], size: Int, turning: Double = 0, muscles: [Muscle]? = nil, dark: Bool = true, columns: Int = 16) {
        let stage = artist.stage(move), orbit = FigOrbit(move, artist.body, gear: stage.gear, aspect: 1)
        let style = FigureStyle(muscles: muscles ?? FigLibrary.entry(move.id)?.muscles ?? [], dark: dark, accent: .blue)
        let scenes = times.map { t in
            style.scene(stage, artist.body, at: t, camera: orbit.camera(yaw: move.yaw + Float(t * turning)), middle: orbit.middle, aspect: 1)
        }
        self.columns = min(columns, max(1, times.count))
        self.size = size
        guard let i = artist.sheet(stage, scenes, width: size, height: size, columns: self.columns), let d = i.dataProvider?.data else { return nil }
        image = i
        data = d
        stride = i.bytesPerRow
    }

    private func start(_ k: Int) -> Int { k / columns * size * stride + k % columns * size * 4 }

    /// How much of picture `k` is covered.
    func solid(_ k: Int) -> Double {
        let p = CFDataGetBytePtr(data)!, from = start(k)
        var n = 0
        for y in 0..<size { for x in 0..<size where p[from + y * stride + x * 4 + 3] > 150 { n += 1 } }
        return Double(n) / Double(size * size)
    }

    /// How much of the figure in picture `k` looks very different from both the one before and the one after, which look
    /// the same.
    func flashing(_ k: Int) -> Double {
        let p = CFDataGetBytePtr(data)!, a = start(k - 1), b = start(k), c = start(k + 1)
        var covered = 0, flashes = 0
        for y in 0..<size {
            for x in 0..<size {
                let o = y * stride + x * 4
                guard p[b + o + 3] > 150 else { continue }
                covered += 1
                var change = 0, back = 0
                for i in 0..<4 {
                    let u = Int(p[a + o + i]), v = Int(p[b + o + i]), w = Int(p[c + o + i])
                    change = max(change, min(abs(v - u), abs(v - w)))
                    back = max(back, abs(u - w))
                }
                if change > 40 && back < change / 2 { flashes += 1 }
            }
        }
        return covered == 0 ? 0 : Double(flashes) / Double(covered)
    }
}

/// Every exercise the app ships with, and names people type in.
enum LibraryProbe {
    struct Named { let id: String; let name: String }

    static var exercises: [Named] {
        var out: [Named] = [], seen = Set<String>()
        func add(_ id: String, _ name: String) { if seen.insert(name).inserted { out.append(Named(id: id, name: name)) } }
        for d in ProgramStore.defaultDays { d.exercises.forEach { add($0.id, $0.name) } }
        for p in PlanLibrary.all { p.days.forEach { $0.exercises.forEach { add($0.id, $0.name) } } }
        for list in ProgramStore.suggestedSwaps.values { list.forEach { add("", $0) } }
        TravelCatalog.all.forEach { add("", $0.name) }
        for t in Calisthenics.tracks { t.steps.forEach { add("", $0.name) } }
        names.forEach { add("", $0) }
        return out.sorted { $0.name < $1.name }
    }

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
        "Run", "Walk", "Hack squat", "T-bar row", "Machine row", "Reverse pec deck", "Trap bar hold", "Assisted dip",
    ]
}
