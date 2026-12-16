import Foundation
import Observation
import SwiftUI

// Animations Claude makes for exercises the built-in library doesn't know (anything that would otherwise get a
// generic stand-in). Claude writes a few key poses as numbers; the phone checks them, saves them and draws them
// with the same renderer as the built-in moves.

// MARK: - A move written as plain numbers

struct MoveSpec: Codable, Hashable {
    struct Limb: Codable, Hashable {
        /// Point the hand or foot reaches, [x, y].
        var reach: [Double]? = nil
        /// Offset from the shoulder or hip that the elbow or knee leans toward, [dx, dy].
        var bend: [Double]? = nil
        /// Fixed angles of the two segments, [upper, lower] in degrees (0 down, 90 forward, 180 up).
        var angles: [Double]? = nil
    }

    struct PoseSpec: Codable, Hashable {
        var hip: [Double]
        var lean: Double
        var arm: Limb
        var farArm: Limb? = nil
        var leg: Limb
        var farLeg: Limb? = nil
        var gear: String? = nil
    }

    struct FrontSpec: Codable, Hashable {
        var abduct: Double
        var elbow: Double? = nil
        var side: Double? = nil
        var gear: String? = nil
        var oneArm: Bool? = nil
    }

    struct PropSpec: Codable, Hashable {
        var type: String
        var points: [Double]
    }

    var view: String? = nil
    var frames: [PoseSpec]? = nil
    var front: [FrontSpec]? = nil
    var props: [PropSpec]? = nil
    var cable: [Double]? = nil
    var landmine: [Double]? = nil
    var seconds: Double? = nil
    var cycle: Bool? = nil
    var slowDown: Bool? = nil
    /// Muscles the exercise works, main one first ("Chest", "Triceps", …).
    var muscles: [String]? = nil

    /// The muscles as the app's muscle groups (unknown names are skipped).
    var muscleGroups: [Muscle] {
        (muscles ?? []).compactMap { name in
            Muscle.allCases.first { $0.rawValue.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        }
    }

    /// The drawable move, or nil if the numbers don't make a usable animation.
    func move() -> Move? {
        moveUnrepaired().map(ExerciseMoves.repaired)
    }

    /// The move exactly as written (used to check it before repairs).
    func moveUnrepaired() -> Move? {
        var m = Move()
        m.seconds = Self.clamp(seconds ?? 2.6, 0.8, 6)
        m.cycle = cycle ?? false
        m.slowDown = slowDown ?? false
        let sideFrames = (frames ?? []).prefix(8).compactMap { $0.pose() }
        if view?.lowercased() == "front" || sideFrames.count < 2 {
            let fronts = (front ?? []).prefix(6).map { f in
                FrontPose(abduct: Self.clamp(f.abduct, -10, 180),
                          elbow: Self.clamp(f.elbow ?? 8, -90, 180),
                          side: Self.clamp(f.side ?? 0, -45, 45),
                          gear: Gear(name: f.gear) ?? .dumbbells,
                          oneArm: f.oneArm ?? false)
            }
            guard fronts.count >= 2 else { return nil }
            m.front = Array(fronts)
        } else {
            m.frames = Array(sideFrames)
        }
        m.props = (props ?? []).prefix(4).compactMap { $0.prop() }
        if let c = cable, c.count >= 2 { m.cable = Self.point(c[0], c[1]) }
        if let l = landmine, l.count >= 2 { m.landmine = Self.point(l[0], l[1]) }
        return m
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v.isFinite ? min(hi, max(lo, v)) : lo
    }

    /// Keeps points on (or just around) the canvas.
    static func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: clamp(x, -20, 140), y: clamp(y, -20, 110))
    }
}

extension MoveSpec.Limb {
    func spec() -> LimbSpec? {
        if let r = reach, r.count >= 2 {
            let b = (bend?.count ?? 0) >= 2 ? (bend ?? [0, 10]) : [0, 10]
            return .ik(MoveSpec.point(r[0], r[1]),
                       CGVector(dx: MoveSpec.clamp(b[0], -40, 40), dy: MoveSpec.clamp(b[1], -40, 40)))
        }
        if let a = angles, a.count >= 2 {
            return .fk(MoveSpec.clamp(a[0], -360, 360), MoveSpec.clamp(a[1], -360, 360))
        }
        return nil
    }
}

extension MoveSpec.PoseSpec {
    func pose() -> Pose? {
        guard hip.count >= 2, let na = arm.spec(), let nl = leg.spec() else { return nil }
        let fa = farArm?.spec() ?? ExerciseMoves.far(na)
        let fl = farLeg?.spec() ?? ExerciseMoves.far(nl)
        return Pose(hip: MoveSpec.point(hip[0], hip[1]), lean: MoveSpec.clamp(lean, -360, 360),
                    na: na, fa: fa, nl: nl, fl: fl, gear: Gear(name: gear) ?? Gear.none)
    }
}

extension MoveSpec.PropSpec {
    func prop() -> Prop? {
        let p = points.map { CGFloat(MoveSpec.clamp($0, -20, 140)) }
        switch type.lowercased() {
        case "bench" where p.count >= 3: return .bench(p[0], p[1], p[2])
        case "incline" where p.count >= 4: return .incline(CGPoint(x: p[0], y: p[1]), CGPoint(x: p[2], y: p[3]))
        case "pad" where p.count >= 4: return .pad(CGPoint(x: p[0], y: p[1]), CGPoint(x: p[2], y: p[3]))
        case "pullbar" where p.count >= 2: return .pullBar(CGPoint(x: p[0], y: p[1]))
        case "dipbar" where p.count >= 2: return .dipBar(CGPoint(x: p[0], y: p[1]))
        case "box" where p.count >= 4: return .box(CGRect(x: p[0], y: p[1], width: max(2, p[2]), height: max(2, p[3])))
        case "wall" where p.count >= 1: return .wall(p[0])
        default: return nil
        }
    }
}

extension Gear {
    init?(name: String?) {
        guard let raw = name else { return nil }
        switch raw.lowercased().replacingOccurrences(of: "_", with: "") {
        case "none": self = Gear.none
        case "barbell": self = .barbell
        case "dumbbells": self = .dumbbells
        case "dumbbell": self = .dumbbell
        case "kettle", "kettlebell": self = .kettle
        case "backbar": self = .backBar
        case "hipbar": self = .hipBar
        case "wheel": self = .wheel
        case "handle", "cable", "rope": self = .handle
        default: return nil
        }
    }
}

// MARK: - Saved animations

enum AIAnimationError: LocalizedError {
    case unreadable
    var errorDescription: String? {
        "Couldn't turn Claude's answer into an animation. Try again."
    }
}

@Observable
final class AIMoves {
    static let shared = AIMoves()
    /// Workout options toggle: make animations automatically for new exercises.
    static let autoKey = "aiAnimationsAuto"
    private static let storeKey = "aiMovesV1"
    /// At most this many automatic ones per app launch, to keep costs predictable.
    private static let autoLimit = 8

    private(set) var specs: [String: MoveSpec] = [:]
    private(set) var working: Set<String> = []
    @ObservationIgnored private var failed: [String: Date] = [:]
    @ObservationIgnored private var cache: [String: Move] = [:]
    @ObservationIgnored private var autoRunning = false
    @ObservationIgnored private var rerun = false
    @ObservationIgnored private var autoMade = 0

    static var autoOn: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }

    static func key(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode([String: MoveSpec].self, from: data) {
            specs = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(specs) { UserDefaults.standard.set(data, forKey: Self.storeKey) }
    }

    /// The saved AI animation for this exercise name, if there is one.
    func move(named name: String) -> Move? {
        let k = Self.key(name)
        guard let spec = specs[k] else { return nil }
        if let m = cache[k] { return m }
        guard let m = spec.move() else { return nil }
        cache[k] = m
        return m
    }

    func has(_ name: String) -> Bool { specs[Self.key(name)] != nil }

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
            guard !k.isEmpty, specs[k] == nil, spec.move() != nil else { continue }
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
            let spec = try await AIAnimator.generate(for: ex)
            cache[k] = nil
            specs[k] = spec
            failed[k] = nil
            save()
        } catch {
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled { failed[k] = .now }
            throw error
        }
    }

    /// Makes animations, one at a time, for exercises that only have a general stand-in.
    /// Runs when the option is on and a Claude key is saved; a failed one waits a day before trying again.
    @MainActor
    func autoCreate() {
        guard Self.autoOn, !(Keychain.get(Keychain.claudeAccount) ?? "").isEmpty else { return }
        if autoRunning { rerun = true; return }
        autoRunning = true
        Task { @MainActor in
            repeat {
                rerun = false
                for ex in Program.allExercises where autoMade < Self.autoLimit && Self.autoOn {
                    let k = Self.key(ex.name)
                    guard !k.isEmpty, specs[k] == nil, !working.contains(k), !ExerciseMoves.hasOwnMove(ex) else { continue }
                    if let f = failed[k], Date.now.timeIntervalSince(f) < 86_400 { continue }
                    do {
                        try await create(for: ex)
                        autoMade += 1
                    } catch {
                        continue
                    }
                }
            } while rerun
            autoRunning = false
        }
    }
}

// MARK: - Asking Claude

enum AIAnimator {
    /// Asks Claude for the move, checks it for unnatural joints, reach and floor problems, and if there are any,
    /// asks once more with the problems listed. Keeps whichever answer has fewer problems.
    static func generate(for ex: Exercise) async throws -> MoveSpec {
        let first = try await ask(prompt(for: ex))
        let problems = check(first)
        guard !problems.isEmpty else { return first }
        let retry = prompt(for: ex) + """


        Your last answer had these problems with natural human movement:
        \(problems.prefix(8).map { "- " + $0 }.joined(separator: "\n"))
        Fix every one of them and reply with ONLY the corrected JSON.
        """
        guard let second = try? await ask(retry) else { return first }
        return check(second).count <= problems.count ? second : first
    }

    private static func ask(_ prompt: String) async throws -> MoveSpec {
        let text = try await NutritionService.askClaude(content: [["type": "text", "text": prompt]], maxTokens: 3000)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let data = String(text[start...end]).data(using: .utf8),
              let spec = try? JSONDecoder().decode(MoveSpec.self, from: data),
              spec.move() != nil else { throw AIAnimationError.unreadable }
        return spec
    }

    /// Problems in the move as Claude wrote it (before the app's automatic joint repair).
    static func check(_ spec: MoveSpec) -> [String] {
        guard let m = spec.moveUnrepaired() else { return ["the move couldn't be read"] }
        return MoveCheck.issues(m)
    }

    static func prompt(for ex: Exercise) -> String {
        let muscles = ex.muscleGroups.map(\.rawValue).joined(separator: ", ")
        let kind = ex.isTimed ? "a timed hold" : (ex.weighted ? "done with added weight" : "a bodyweight move")
        return """
        You animate the small stick figure a gym app shows for each exercise. Make one for "\(ex.name)" (\(kind)\(muscles.isEmpty ? "" : ", works \(muscles)")).

        THE FIGURE (side view, facing right):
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

        MUSCLES: "muscles" lists the muscles it works, the main one first, using only these names: Chest, Back, Shoulders, Biceps, Triceps, Quads, Hamstrings, Glutes, Core, Forearms. The app highlights them on the figure.

        EXAMPLES (copy this format exactly):
        Back squat: {"muscles":["Quads","Glutes","Hamstrings","Core"],"seconds":2.8,"frames":[{"hip":[60,54],"lean":6,"arm":{"reach":[59.7,28.1],"bend":[-8,6]},"leg":{"reach":[64,92],"bend":[14,-2]},"gear":"backBar"},{"hip":[49,73],"lean":38,"arm":{"reach":[62,52.5],"bend":[-8,6]},"leg":{"reach":[64,92],"bend":[14,-2]},"gear":"backBar"}]}
        Bench press: {"muscles":["Chest","Triceps","Shoulders"],"seconds":2.6,"props":[{"type":"bench","points":[26,82,68]}],"frames":[{"hip":[70,64],"lean":-90,"arm":{"reach":[45,38],"bend":[2,14]},"leg":{"reach":[90,92],"bend":[2,-12]},"gear":"barbell"},{"hip":[70,64],"lean":-90,"arm":{"reach":[49,56],"bend":[2,14]},"leg":{"reach":[90,92],"bend":[2,-12]},"gear":"barbell"}]}
        Dumbbell curl: {"muscles":["Biceps","Forearms"],"seconds":2.2,"frames":[{"hip":[60,54],"lean":0,"arm":{"angles":[2,6]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"},{"hip":[60,54],"lean":0,"arm":{"angles":[8,150]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"dumbbells"}]}
        Push-up: {"muscles":["Chest","Triceps","Shoulders","Core"],"seconds":2.2,"frames":[{"hip":[56.6,74.3],"lean":64.2,"arm":{"reach":[80,91],"bend":[-10,6]},"leg":{"reach":[22,91],"bend":[0,-4]}},{"hip":[54.5,84.9],"lean":79.3,"arm":{"reach":[80,91],"bend":[-10,6]},"leg":{"reach":[22,91],"bend":[0,-4]}}]}
        Triceps pushdown: {"muscles":["Triceps"],"seconds":2.2,"cable":[76,-12],"frames":[{"hip":[60,54],"lean":8,"arm":{"angles":[6,150]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"handle"},{"hip":[60,54],"lean":8,"arm":{"angles":[4,2]},"leg":{"reach":[62,92],"bend":[10,0]},"gear":"handle"}]}
        Lateral raise: {"muscles":["Shoulders"],"view":"front","seconds":2.4,"front":[{"abduct":8,"gear":"dumbbells"},{"abduct":86,"gear":"dumbbells"}]}

        Reply with ONLY the JSON object for "\(ex.name)", no other text.
        """
    }
}
