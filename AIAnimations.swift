import Foundation
import Observation
import SwiftUI

// Animations Claude makes for exercises the built-in library doesn't know (anything that would otherwise get a
// general stand-in). Claude names the library's movement that looks the same, or writes a few key poses as numbers; the
// phone checks them, saves them and moves the same figure with them (Figure/FigureSketch.swift).

// MARK: - Saved animations

enum AIAnimationError: LocalizedError {
    case unreadable, unnatural
    var errorDescription: String? {
        switch self {
        case .unreadable: "Couldn't turn Claude's answer into an animation. Try again."
        case .unnatural: "Claude's animation didn't move like a real person, so the general one stays. You can try again."
        }
    }
}

@Observable
final class AIMoves {
    static let shared = AIMoves()
    /// Workout options toggle: make animations automatically for new exercises.
    static let autoKey = "aiAnimationsAuto"
    private static let storeKey = "aiMovesV1", verdictKey = "aiMovesCheckedV1", gaveUpKey = "aiMovesGaveUpV1"
    private static let failedKey = "aiMovesFailedV1"
    /// Asks for at most this many automatically per app launch, to keep costs predictable.
    private static let autoLimit = 8

    private(set) var specs: [String: MoveSpec] = [:]
    private(set) var working: Set<String> = []
    /// Exercises whose answer couldn't be used, and when. It was still paid for, so the automatic option waits a day before
    /// asking again.
    @ObservationIgnored private var failed: [String: Date] = [:]
    /// Exercises Claude couldn't draw a natural animation for, and when: the automatic option leaves them alone for a while.
    @ObservationIgnored private var gaveUp: [String: Date] = [:]
    /// Movements already worked out; nil for one that wouldn't look right.
    @ObservationIgnored private var cache: [String: FigMove?] = [:]
    /// Whether an animation moves like a person on the real figure, and which numbers that was about.
    private struct Verdict: Codable, Equatable { var mark: String; var fine: Bool }
    @ObservationIgnored private var verdicts: [String: Verdict] = [:]
    @ObservationIgnored private var looking: Set<String> = []
    /// Goes up when one has been looked at, so whatever waits for it shows it.
    private(set) var looks = 0
    private static let desk = DispatchQueue(label: "a look at custom animations", qos: .userInitiated)
    @ObservationIgnored private var autoRunning = false
    @ObservationIgnored private var rerun = false
    @ObservationIgnored private var autoAsked = 0

    static var autoOn: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }

    static func key(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode([String: MoveSpec].self, from: data) {
            specs = saved
        }
        if let data = UserDefaults.standard.data(forKey: Self.verdictKey), let saved = try? JSONDecoder().decode([String: Verdict].self, from: data) { verdicts = saved }
        gaveUp = UserDefaults.standard.dictionary(forKey: Self.gaveUpKey) as? [String: Date] ?? [:]
        failed = UserDefaults.standard.dictionary(forKey: Self.failedKey) as? [String: Date] ?? [:]
    }

    private func save() {
        if let data = try? JSONEncoder().encode(specs) { UserDefaults.standard.set(data, forKey: Self.storeKey) }
        saveVerdicts()
    }

    private func saveVerdicts() {
        verdicts = verdicts.filter { specs[$0.key] != nil }
        if let data = try? JSONEncoder().encode(verdicts) { UserDefaults.standard.set(data, forKey: Self.verdictKey) }
        UserDefaults.standard.set(gaveUp, forKey: Self.gaveUpKey)
        UserDefaults.standard.set(failed, forKey: Self.failedKey)
    }

    /// The saved AI animation for this exercise name, once it's known to move like a person. The first time that takes a
    /// moment in the background; until then there is none.
    func move(named name: String) -> FigMove? {
        let k = Self.key(name)
        guard let spec = specs[k] else { return nil }
        _ = looks
        if let m = cache[k] { return m }
        let mark = spec.mark, m = spec.move(id: "ai \(k) \(mark)")
        // One of the app's own needs no look.
        if m == nil || spec.likeEntry != nil || verdicts[k]?.mark == mark {
            let shown = spec.likeEntry != nil || verdicts[k]?.fine == true ? m : nil
            cache[k] = .some(shown)
            return shown
        }
        Task { @MainActor in await self.look(at: k) }
        return nil
    }

    /// Whether there is one that can be shown (one that's still being looked at counts).
    func has(_ name: String) -> Bool {
        let k = Self.key(name)
        if move(named: name) != nil { return true }
        if cache[k] != nil { return false }
        return specs[k]?.isReadable ?? false
    }

    /// Goes through a saved animation with the real figure, unless that's been done, and keeps the outcome.
    /// Returns whether it moves like a person.
    @MainActor
    @discardableResult
    private func look(at k: String) async -> Bool {
        guard let spec = specs[k] else { return false }
        if spec.likeEntry != nil { return true }
        let mark = spec.mark
        if let v = verdicts[k], v.mark == mark { return v.fine }
        guard looking.insert(k).inserted else { return true }
        let fine = await Self.inspect(spec).isEmpty
        looking.remove(k)
        // Replaced by a new one in the meantime: that one gets its own look.
        guard specs[k]?.mark == mark else { return true }
        settle(k, mark, fine)
        return fine
    }

    @MainActor
    private func settle(_ k: String, _ mark: String, _ fine: Bool) {
        verdicts[k] = Verdict(mark: mark, fine: fine)
        cache[k] = nil
        saveVerdicts()
        looks += 1
    }

    /// What a real body couldn't do in it. One at a time, in the background.
    static func inspect(_ spec: MoveSpec) async -> [String] {
        await withCheckedContinuation { done in desk.async { done.resume(returning: spec.faults()) } }
    }

    /// Muscles Claude listed with this exercise's animation, if any.
    func muscles(named name: String) -> [Muscle]? {
        guard let m = specs[Self.key(name)]?.muscleGroups, !m.isEmpty else { return nil }
        return m
    }
    func isWorking(_ name: String) -> Bool { working.contains(Self.key(name)) }

    /// Adds animations from a backup; ones already on this phone are kept. Returns how many were added.
    @discardableResult
    func merge(_ incoming: [String: MoveSpec]) -> Int {
        var added = 0
        for (name, spec) in incoming {
            let k = Self.key(name)
            guard !k.isEmpty, specs[k] == nil, spec.isReadable else { continue }
            specs[k] = spec
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    /// Goes back to the built-in (or general) animation.
    func remove(_ name: String) {
        let k = Self.key(name)
        specs[k] = nil
        cache[k] = nil
        save()
    }

    /// Asks Claude for an animation and saves it.
    @MainActor
    func create(for ex: Exercise) async throws {
        let k = Self.key(ex.name)
        guard !k.isEmpty, !working.contains(k) else { return }
        working.insert(k)
        defer { working.remove(k) }
        do {
            // It comes back only when it moves like a person.
            let spec = try await AIAnimator.generate(for: ex)
            specs[k] = spec
            failed[k] = nil
            gaveUp[k] = nil
            settle(k, spec.mark, true)
            save()
        } catch {
            if case AIAnimationError.unnatural = error { gaveUp[k] = .now }
            if Self.wasAnswered(error) {
                failed[k] = .now
                saveVerdicts()
            }
            throw error
        }
    }

    /// Whether Claude did answer, only nothing could be made of it.
    private static func wasAnswered(_ error: Error) -> Bool {
        switch error {
        case is AIAnimationError, NutritionError.unreadable, NutritionError.declined, NutritionError.tooLong: true
        default: false
        }
    }

    /// Makes animations, one at a time, for exercises that only have a general stand-in (also when an older one doesn't
    /// look right on today's figure). Runs when the option is on and a Claude key is saved; a failed one waits a day
    /// before trying again, one Claude can't draw a month.
    @MainActor
    func autoCreate() {
        guard Self.autoOn, Keychain.claudeKey != nil else { return }
        if autoRunning { rerun = true; return }
        autoRunning = true
        Task { @MainActor in
            repeat {
                rerun = false
                for ex in Program.usedExercises where autoAsked < Self.autoLimit && Self.autoOn {
                    let k = Self.key(ex.name)
                    guard !k.isEmpty, !working.contains(k), !ExerciseMoves.hasOwnMove(ex) else { continue }
                    if let f = failed[k], Date.now.timeIntervalSince(f) < 86_400 { continue }
                    if let g = gaveUp[k], Date.now.timeIntervalSince(g) < 30 * 86_400 { continue }
                    if specs[k] != nil, await look(at: k) { continue }
                    do {
                        autoAsked += 1
                        try await create(for: ex)
                    } catch {
                        // No connection, a wrong key or too busy: the next one wouldn't get through either.
                        if !Self.wasAnswered(error) { break }
                    }
                }
            } while rerun
            autoRunning = false
        }
    }
}

// MARK: - Asking Claude

enum AIAnimator {
    /// Asks Claude for the move and goes through it: the numbers for joints, reach and floor, then the real figure for
    /// anything going through the body, a bench or a cable. If something's wrong, it asks once more with the problems
    /// listed. Only an animation that moves like a person comes back.
    static func generate(for ex: Exercise) async throws -> MoveSpec {
        let first = try await ask(prompt(for: ex))
        let faults = await AIMoves.inspect(first), problems = first.problems + faults
        guard !problems.isEmpty else { return first }
        let retry = prompt(for: ex) + """


        Your last answer had these problems with natural human movement:
        \(problems.prefix(8).map { "- " + $0 }.joined(separator: "\n"))
        Fix every one of them and reply with ONLY the corrected JSON.
        """
        // The app evens out small mistakes in the numbers; what the figure can't do is what counts.
        if let second = try? await ask(retry), await AIMoves.inspect(second).isEmpty {
            return second.problems.count <= first.problems.count || !faults.isEmpty ? second : first
        }
        guard faults.isEmpty else { throw AIAnimationError.unnatural }
        return first
    }

    private static func ask(_ prompt: String) async throws -> MoveSpec {
        let text = try await NutritionService.askClaude(content: [["type": "text", "text": prompt]], maxTokens: 3000)
        guard let data = NutritionService.json(in: text), let spec = try? JSONDecoder().decode(MoveSpec.self, from: data),
              spec.isReadable else { throw AIAnimationError.unreadable }
        return spec
    }

    static func prompt(for ex: Exercise) -> String {
        let muscles = ex.muscleGroups.map(\.rawValue).joined(separator: ", ")
        let kind = ex.isTimed ? "a timed hold" : (ex.weighted ? "done with added weight" : "a bodyweight move")
        return """
        A gym app shows a 3D person doing each exercise. Pick or make the animation for "\(ex.name)" (\(kind)\(muscles.isEmpty ? "" : ", works \(muscles)")).

        FIRST CHOICE, one of the app's own animations. If one of these looks the same (the same body position, the same joints moving, the same kind of equipment; only the grip, tempo, brand or name differs), reply with just {"like":"<name from this list>","muscles":[…]}:
        \(FigLibrary.ids.joined(separator: ", ")).

        OTHERWISE describe the movement as key poses of a stick figure. The app puts its joint angles on the 3D person.

        THE STICK FIGURE (side view, facing right):
        - Canvas: x 0 to 120 (left to right), y -14 to 100 (y grows DOWNWARD). The floor is y = 92.
        - "hip" is the hip point [x, y]. "lean" tilts the torso: 0 = upright, 90 = torso horizontal with the head toward +x (bent over or lying face down), -90 = lying with the head toward -x (on your back on a bench), 180 = upside down.
        - Torso length 26 (shoulder = hip + 26 along the lean), head 10.5 past the shoulder.
        - Arm: upper 14 + forearm 13 (max reach 27 from the shoulder). Leg: thigh 19.5 + shin 19.5 (max reach 39 from the hip).
        - Each limb is either {"reach":[x,y],"bend":[dx,dy]} (hand or foot goes to that canvas point; "bend" is an offset from the shoulder or hip that the elbow or knee leans toward: knees usually bend forward like [10,0], elbows back and down like [-6,10]) or {"angles":[upper,lower]} (absolute angles in degrees for both segments: 0 = straight down, 90 = forward (+x), 180 = straight up, -90 = backward).
        - "arm" and "leg" are the near side. Add "farArm" or "farLeg" (same format) only when the far side does something different (lunges, one-arm moves); otherwise it copies the near side.
        - "gear": none, barbell, dumbbells (one in each hand), dumbbell (one hand only), kettle (kettlebell or one dumbbell held with both hands), backBar (barbell on the upper back), hipBar (bar on the hips), wheel (ab wheel), handle (cable handle, rope or machine handle).
        - Optional "props": {"type":"bench","points":[x0,x1,topY]}, {"type":"incline","points":[x1,y1,x2,y2]}, {"type":"pad","points":[x1,y1,x2,y2]}, {"type":"pullBar","points":[x,y]}, {"type":"dipBar","points":[x,y]}, {"type":"box","points":[x,y,width,height]}, {"type":"wall","points":[x]}.
        - Optional "cable":[x,y] draws a cable from that anchor to the hand. Optional "landmine":[x,y] draws a landmine bar pivoting there.
        - Standing reference: hip [60,54], feet reach [62,92].

        FRONT VIEW (only for raises out to the sides): {"view":"front","seconds":2.4,"front":[{"abduct":8,"gear":"dumbbells"},{"abduct":86,"gear":"dumbbells"}]}. "abduct" is the arm angle out to the side (0 down, 90 shoulder height); optional "elbow" bend, "side" torso side bend, "oneArm": true.

        MOTION:
        - "frames": 2 to 6 key poses. It plays first to last and back again for one rep; "seconds" is the time for one rep (1.5 to 4).
        - "cycle": true loops through the frames in order instead (walking, alternating sides). "slowDown": true for quick up, slow down.
        - Keep the body, hands and feet inside the canvas, standing or lying on the floor or on the props, and limbs within reach.

        NATURAL HUMAN MOVEMENT (the app checks every frame and the motion between them):
        - Knees only bend one way: the shin folds BACK under the thigh. With "angles", the lower angle must be equal to or SMALLER than the upper one (by 0 to 160). A standing leg is straight or slightly bent with the knee in front of the hip-ankle line.
        - Elbows only bend one way: the forearm folds FORWARD and up toward the upper arm's front. With "angles", the lower angle must be equal to or LARGER than the upper one (by 0 to 160). Never bend an elbow backwards.
        - Anything gripping something fixed stays fixed: hands on a pull-up or dip bar, the floor in push-ups and planks, a bench or a machine handle path. Use the SAME "reach" point for that hand in every frame and move the hip/torso instead.
        - Feet stay planted on the floor (y 92) in standing moves: same foot point in every frame.
        - Pull-ups and chin-ups: hang with straight arms, then pull until the chin clears the bar (head above the bar); elbows drive down in front of the torso; knees slightly bent with the feet behind.
        - Rows and pulls: the elbow travels back past the torso, close to the body. Presses: the elbow stays under the hand.
        - Moves where the elbows flare out to the sides (face pulls, rear-delt flyes standing upright, upright rows, external rotations) read best from the FRONT view.
        - Joints move smoothly between frames; add a middle frame when a limb travels in an arc (like the bar path in a pull-up or a squat).

        MUSCLES: "muscles" lists the muscles it works, the main one first, using only these names: \(Muscle.allCases.map(\.rawValue).joined(separator: ", ")). The app highlights them on the figure.

        EXAMPLES (copy this format exactly):
        Paused barbell bench press: {"like":"bench press","muscles":["Chest","Triceps","Shoulders"]}
        Back squat: {"muscles":["Quads","Glutes","Hamstrings","Core"],"seconds":2.8,"frames":[{"hip":[60,54],"lean":6,"arm":{"reach":[59.7,28.1],"bend":[-8,6]},"leg":{"reach":[64,92],"bend":[14,-2]},"gear":"backBar"},{"hip":[49,73],"lean":38,"arm":{"reach":[62,52.5],"bend":[-8,6]},"leg":{"reach":[64,92],"bend":[14,-2]},"gear":"backBar"}]}
        Bench press: {"muscles":["Chest","Triceps","Shoulders"],"seconds":2.6,"props":[{"type":"bench","points":[26,82,68]}],"frames":[{"hip":[70,64],"lean":-90,"arm":{"reach":[45,38],"bend":[2,14]},"leg":{"reach":[90,92],"bend":[2,-12]},"gear":"barbell"},{"hip":[70,64],"lean":-90,"arm":{"reach":[49,56],"bend":[2,14]},"leg":{"reach":[90,92],"bend":[2,-12]},"gear":"barbell"}]}
        Dumbbell curl: {"muscles":["Biceps","Forearms"],"seconds":2.2,"frames":[{"hip":[60,54],"lean":0,"arm":{"angles":[2,6]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"},{"hip":[60,54],"lean":0,"arm":{"angles":[8,150]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"}]}
        Push-up: {"muscles":["Chest","Triceps","Shoulders","Core"],"seconds":2.2,"frames":[{"hip":[57.2,74.2],"lean":64.5,"arm":{"reach":[80,91],"bend":[-10,6]},"leg":{"angles":[-64.5,-64.5]}},{"hip":[60.4,84.4],"lean":80.3,"arm":{"reach":[80,91],"bend":[-10,6]},"leg":{"angles":[-80.3,-80.3]}}]}
        Triceps pushdown: {"muscles":["Triceps"],"seconds":2.2,"cable":[76,-12],"frames":[{"hip":[60,54],"lean":8,"arm":{"angles":[6,150]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"handle"},{"hip":[60,54],"lean":8,"arm":{"angles":[4,2]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"handle"}]}
        Lateral raise: {"muscles":["Shoulders"],"view":"front","seconds":2.4,"front":[{"abduct":8,"gear":"dumbbells"},{"abduct":86,"gear":"dumbbells"}]}

        Reply with ONLY the JSON object for "\(ex.name)", no other text.
        """
    }
}
