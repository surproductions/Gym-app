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

    /// Exercises people add themselves, the way they'd type them.
    func testNamesPeopleType() {
        let expected = [
            "Shrugs": "dumbbell shrug", "DB Shrugs": "dumbbell shrug", "Barbell Shrug": "barbell shrug", "Trap bar shrug": "barbell shrug",
            "Front raises": "front raise", "Plate front raise": "front raise", "Tricep kickbacks": "triceps kickback", "Dumbbell Kickback": "triceps kickback",
            "Cable tricep kickback": "triceps kickback", "Glute kickbacks": "glute kickback", "Donkey kicks": "glute kickback", "Cable glute kickback": "cable kickback",
            "Wrist curls": "wrist curl", "Reverse wrist curl": "wrist curl", "Reverse curls": "reverse curl", "EZ bar reverse curl": "reverse curl",
            "Concentration curls": "concentration curl", "Nordic curls": "nordic curl", "Nordic hamstring curl": "nordic curl", "Glute-ham raise": "nordic curl",
            "Straight arm pulldown": "straight-arm pulldown", "Straight-arm lat pulldown": "straight-arm pulldown", "Lat prayer": "straight-arm pulldown",
            "Sumo deadlift": "sumo deadlift", "KB swings": "kettlebell swing", "Kettlebell swing": "kettlebell swing", "Thrusters": "thruster",
            "Side lunges": "side lunge", "Lateral lunge": "side lunge", "Cossack squat": "side lunge", "Wall sit": "wall sit",
            "Seated calf raise": "seated calf raise", "Calf raises": "calf raise", "Back extensions": "back extension", "Hyperextension": "back extension",
            "Hip abduction machine": "hip abduction", "Hip adductor": "hip adduction", "Bird dogs": "bird dog", "Superman hold": "superman",
            "Russian twists": "russian twist", "Bicycle crunches": "bicycle crunch", "Sit-ups": "sit-up", "Situps": "sit-up", "Decline sit-up": "decline sit-up",
            "Crunches": "crunch", "V-ups": "v-up", "Mountain climbers": "mountain climber", "Wood chops": "cable woodchop", "Cable woodchopper": "cable woodchop",
            "Knee push-ups": "knee push-up", "Kneeling pushup": "knee push-up", "Handstand push-ups": "handstand push-up", "HSPU": "handstand push-up",
            "Wall handstand": "wall handstand", "Decline bench press": "decline bench press", "Decline DB press": "decline dumbbell press", "Decline push-up": "decline push-up",
            "Jump squats": "jump squat", "Squat jumps": "jump squat", "Box jumps": "box jump", "Box squat": "barbell squat", "Burpees": "burpee",
            "Jumping jacks": "jumping jack", "Jump rope": "jump rope", "Skipping": "jump rope", "Double unders": "jump rope", "High knees": "high knees",
            "Stationary bike": "bike", "Assault bike": "bike", "Cycling": "bike", "Spin class": "bike", "Rower": "rowing machine", "Rowing machine": "rowing machine",
            "Rowing": "rowing machine", "Row erg": "rowing machine", "Machine row": "machine row", "Seated row machine": "machine row", "Barbell row": "barbell row",
            "Push press": "overhead press", "Dumbbell push press": "dumbbell shoulder press", "Elliptical": "walk", "Treadmill run": "run",
        ]
        for (name, id) in expected { XCTAssertEqual(FigLibrary.id(named: name), id, name) }
        for name in ["Crab walk", "Lateral band walk", "Battle ropes", "Sled push"] { XCTAssertNil(FigLibrary.id(named: name), "\(name) isn't one of the library's movements") }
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
        // Unoptimized code takes a good half second for each.
        executionTimeAllowance = 300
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
        XCTAssertGreaterThan(ids.count, 170)
        XCTAssertTrue(report.isEmpty, "Unnatural movement:\n" + report.sorted().joined(separator: "\n"))
    }

    func testTakingHoldClosesTheHand() {
        var arm = FigMoves.stand.armL
        XCTAssertLessThan(arm.fist, 0.9, "A hanging hand is relaxed")
        arm.mode = .grip
        XCTAssertEqual(arm.fist, 1)
    }

    /// Pressed out, hanging or holding a weight, arms get straight. Only where they hold something close do they stay
    /// bent all through.
    func testArmsGetStraight() throws {
        let body = try XCTUnwrap(FigureBody.current, "The figure's body isn't in the app")
        let bent: Set = [
            "barbell squat", "front squat", "goblet squat", "hack squat", "leg press", "bodyweight lunge", "bodyweight split squat", "side lunge",
            "wall sit", "leg extension", "seated leg curl", "lying leg curl", "hip abduction", "hip adduction", "seated calf raise", "hip thrust",
            "good morning", "nordic curl", "back extension", "cable kickback", "machine lateral raise", "wrist curl", "captain's chair leg raise",
            "crunch", "decline sit-up", "cable crunch", "bicycle crunch", "sit-up", "russian twist", "dragon flag", "plank", "side plank",
            "jump rope", "high knees", "bike", "run",
        ]
        var never: [String] = []
        for id in FigLibrary.ids where !bent.contains(id) {
            guard let move = FigLibrary.move(id) else { continue }
            var least: Float = 180
            for k in 0..<24 {
                let elbows = move.state(body, at: Double(move.seconds) * Double(k) / 24).flex
                least = min(least, elbows[0], elbows[1])
            }
            if least > 32 { never.append("\(id) (\(Int(least))°)") }
        }
        XCTAssertTrue(never.isEmpty, "Elbows that never get straight: " + never.joined(separator: ", "))
        XCTAssertTrue(bent.isSubset(of: FigLibrary.ids), "No longer in the library: \(bent.subtracting(FigLibrary.ids))")
    }

    /// Movements a picture can't show to be wrong: the elbow goes to the opposite knee, a heavy bar goes straight up and
    /// down over the feet, and a walking leg lands and stands nearly straight and folds as it swings.
    func testMovementsAreCoordinated() throws {
        let body = try XCTUnwrap(FigureBody.current, "The figure's body isn't in the app")
        func states(_ id: String) throws -> [FigState] {
            let move = try XCTUnwrap(FigLibrary.move(id), id)
            return (0..<40).map { move.state(body, at: Double(move.seconds) * Double($0) / 40) }
        }
        let left = Bone.side(0), right = Bone.side(1), elbow = Bone.foreArm1, knee = Bone.shin1
        let bicycle = try states("bicycle crunch")
        let across = bicycle.map { ($0.joint[right + elbow] - $0.joint[left + knee]).length }.min() ?? 999
        let same = bicycle.map { ($0.joint[right + elbow] - $0.joint[right + knee]).length }.min() ?? 0
        XCTAssertLessThan(across, same - 8, "The elbow goes to the knee on its own side")

        for id in ["deadlift", "sumo deadlift", "trap bar deadlift", "romanian deadlift"] {
            let z = try states(id).map { ($0.grip[0].z + $0.grip[1].z) / 2 }
            XCTAssertLessThan((z.max() ?? 99) - (z.min() ?? 0), 6, "\(id): the bar swings forward or back")
        }
        let bar = try states("good morning").map { ($0.grip[0].z + $0.grip[1].z) / 2 }
        XCTAssertLessThan(bar.max() ?? 99, 13, "good morning: the bar goes past the toes")

        let bend = try states("walk").map { $0.flex[2] }
        XCTAssertLessThan(bend[0], 28, "walk: lands on a bent knee")
        XCTAssertLessThan(bend.min() ?? 99, 14, "walk: never stands on a straight leg")
        XCTAssertGreaterThan(bend.max() ?? 0, 55, "walk: the knee hardly folds as the leg swings")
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

    /// Colors never flash: 60 pictures a second with the camera turning like in the app, as small as in a list, and no
    /// spot shows for one picture what wasn't right beside it before and after. A few exercises all the way through, and
    /// every other one at six moments. Where something moves so fast that it isn't beside its old place a sixtieth of a
    /// second later (a jump rope, a jump), the pictures are closer together: movement isn't flashing.
    func testColorsDoNotFlash() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn"), checks = FigureChecks(artist.body)
        let whole: Set = ["bench press", "lat pulldown", "cable fly", "seated cable row"], start = Date()
        var worst: [(share: Double, what: String)] = [], pictures = 0
        for id in FigLibrary.ids {
            guard let move = FigLibrary.move(id), !move.still else { continue }
            let all = whole.contains(id), moments = all ? Int(move.seconds * 60) - 2 : 6
            let times = (0..<moments).flatMap { k -> [Double] in
                if all { return k == 0 ? [0, 1 / 60, 2 / 60] : [Double(k + 2) / 60] }
                let t = Double(move.seconds) * (Double(k) + 0.5) / Double(moments), gear = artist.stage(move).gear
                let fast = max(checks.travel(move, gear, from: t - 1 / 60, to: t), checks.travel(move, gear, from: t, to: t + 1 / 60))
                let gap = 1 / 60 * Double(min(1, 3 / max(0.01, fast)))
                return [t - gap, t, t + gap]
            }
            let film = try XCTUnwrap(Film(move, artist, at: times, size: 126, turning: 12), id)
            var shares = [Double](repeating: 0, count: moments)
            shares.withUnsafeMutableBufferPointer { out in
                nonisolated(unsafe) let out = out
                DispatchQueue.concurrentPerform(iterations: moments) { k in out[k] = film.flashing(all ? k + 1 : k * 3 + 1) }
            }
            pictures += times.count
            let k = shares.indices.max { shares[$0] < shares[$1] } ?? 0
            worst.append((shares[k], "\(id) \(String(format: "%.2f%% at %.2f s", shares[k] * 100, times[all ? k + 1 : k * 3 + 1]))"))
        }
        worst.sort { $0.share > $1.share }
        print("FIGURE looked for flashes in \(pictures) pictures of \(worst.count) exercises in \(String(format: "%.0f", Date().timeIntervalSince(start))) s; the most: " + worst.prefix(6).map(\.what).joined(separator: ", "))
        let bad = worst.filter { $0.share > 0.015 }
        XCTAssertTrue(bad.isEmpty, "Flashes: " + bad.map(\.what).joined(separator: ", "))
    }

    /// A sheet of pictures holds each one where it belongs, just as it looks when it's drawn alone.
    func testSheetKeepsPicturesApart() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn"), move = try XCTUnwrap(FigLibrary.move("dumbbell curl"))
        let times = [0, 0.5, 1, 1.5, 2], sheet = try XCTUnwrap(Film(move, artist, at: times, size: 90, columns: 3))
        for (k, t) in times.enumerated() {
            let alone = try XCTUnwrap(Film(move, artist, at: [t], size: 90))
            XCTAssertGreaterThan(alone.solid(0), 0.05)
            XCTAssertLessThan(sheet.difference(k, from: alone), 0.002, "Picture \(k)")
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

    /// An animation Claude made shows once the figure has been through it. One that a real body couldn't do never does,
    /// and what's wrong with it is put in words.
    @MainActor
    func testOnlyNaturalCustomAnimationsShow() async throws {
        func spec(_ json: String) throws -> MoveSpec { try JSONDecoder().decode(MoveSpec.self, from: Data(json.utf8)) }
        let fine = try spec(#"{"muscles":["Biceps"],"seconds":2.2,"frames":[{"hip":[60,54],"lean":0,"arm":{"angles":[2,6]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"},{"hip":[60,54],"lean":0,"arm":{"angles":[8,150]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"}]}"#)
        let floating = try spec(#"{"seconds":2,"frames":[{"hip":[60,20],"lean":0,"arm":{"angles":[2,6]},"leg":{"angles":[0,0]}},{"hip":[60,20],"lean":60,"arm":{"angles":[2,6]},"leg":{"angles":[60,50]}}]}"#)
        XCTAssertTrue(floating.faults().contains { $0.contains("floats in the air") }, "\(floating.faults())")
        XCTAssertNotEqual(fine.mark, floating.mark)

        let ai = AIMoves.shared, good = "Figure test curl \(UUID().uuidString)", bad = "Figure test float \(UUID().uuidString)"
        defer { ai.remove(good); ai.remove(bad) }
        XCTAssertEqual(ai.merge([good: fine, bad: floating]), 2)
        XCTAssertTrue(ai.has(good))
        for _ in 0..<600 where ai.move(named: good) == nil || ai.has(bad) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(ai.move(named: good))
        XCTAssertNil(ai.move(named: bad))
        XCTAssertFalse(ai.has(bad))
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
            style.scene(stage, artist.body, at: t, camera: orbit.camera(yaw: move.yaw + Float(t * turning)), middle: orbit.middle, aspect: 1, pixels: size)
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

    /// How much of picture `k` isn't the same as the only picture of another film.
    func difference(_ k: Int, from other: Film) -> Double {
        let p = CFDataGetBytePtr(data)!, q = CFDataGetBytePtr(other.data)!, from = start(k)
        var n = 0
        for y in 0..<size {
            for x in 0..<size * 4 {
                let mine = Int(p[from + y * stride + x]), its = Int(q[y * other.stride + x])
                if abs(mine - its) > 8 { n += 1 }
            }
        }
        return Double(n) / Double(size * size * 4)
    }

    /// How much of the figure in picture `k` has a color that isn't within two pixels of the same spot in the picture
    /// before, nor in the one after. (A limb that moves was right beside it.)
    func flashing(_ k: Int) -> Double {
        let p = CFDataGetBytePtr(data)!, a = start(k - 1), b = start(k), c = start(k + 1)
        var covered = 0, flashes = 0
        /// Whether a channel is brighter or darker than everything around the same spot in another picture.
        func odd(_ v: Int, _ other: Int, _ x: Int, _ y: Int, _ i: Int) -> Bool {
            var lo = 255, hi = 0
            for yy in max(0, y - 2)...min(size - 1, y + 2) {
                for xx in max(0, x - 2)...min(size - 1, x + 2) { let u = Int(p[other + yy * stride + xx * 4 + i]); lo = min(lo, u); hi = max(hi, u) }
            }
            return v > hi + 24 || v < lo - 24
        }
        for y in 0..<size {
            for x in 0..<size {
                let o = y * stride + x * 4
                guard p[b + o + 3] > 150 else { continue }
                covered += 1
                var before = false, after = false
                for i in 0..<4 {
                    let u = Int(p[a + o + i]), v = Int(p[b + o + i]), w = Int(p[c + o + i])
                    if !before, abs(v - u) > 24 { before = odd(v, a, x, y, i) }
                    if !after, abs(v - w) > 24 { after = odd(v, c, x, y, i) }
                }
                if before && after { flashes += 1 }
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
