import Foundation

// Exercises the library doesn't have. Claude names the library's movement that looks the same, or describes one as a few
// stick-figure poses seen from the side. This file reads that, checks it and turns it into a movement of the real
// figure: the same joint angles on a body with real proportions, with feet, hands and back staying where they rest.

// MARK: - As it's written down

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

    /// The library's movement that looks the same; then only the muscles are needed besides.
    var like: String? = nil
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
        let named = (muscles ?? []).compactMap { name in
            Muscle.allCases.first { $0.rawValue.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        }
        return named.isEmpty ? likeEntry?.muscles ?? [] : named
    }

    /// The library's movement it points at.
    var likeEntry: FigLibrary.Entry? {
        guard let like else { return nil }
        let name = like.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return FigLibrary.entry(name) ?? FigLibrary.id(named: name).flatMap(FigLibrary.entry)
    }

    /// The movement for the figure, or nil when the numbers don't make one. The id must be the exercise's own.
    func move(id: String) -> FigMove? { likeEntry?.move ?? sketch()?.repaired().move(id: id) }

    /// Whether it says enough to make a movement from.
    var isReadable: Bool { likeEntry != nil || sketch() != nil }

    /// What's wrong with it, in words Claude can act on. Empty when it's fine.
    var problems: [String] {
        if likeEntry != nil { return [] }
        guard let s = sketch() else { return ["the move couldn't be read"] }
        return s.problems()
    }

    /// The stick figure exactly as written, or nil when it isn't one.
    func sketch() -> FigSketch? {
        var s = FigSketch()
        s.seconds = Self.clamp(seconds ?? 2.6, 0.8, 6)
        s.cycle = cycle ?? false
        s.slowDown = slowDown ?? false
        let side = (frames ?? []).prefix(8).compactMap { $0.pose() }
        if view?.lowercased() == "front" || side.count < 2 {
            s.front = (front ?? []).prefix(6).map { f in
                FigSketch.Front(abduct: Self.clamp(f.abduct, -10, 180), elbow: Self.clamp(f.elbow ?? 8, -90, 180),
                                side: Self.clamp(f.side ?? 0, -45, 45), gear: FigSketch.Gear(f.gear) ?? .dumbbells, oneArm: f.oneArm ?? false)
            }
            guard s.front.count >= 2 else { return nil }
        } else {
            s.frames = side
        }
        s.props = (props ?? []).prefix(4).compactMap { $0.prop() }
        if let c = cable, c.count >= 2 { s.cable = Self.point(c[0], c[1]) }
        if let l = landmine, l.count >= 2 { s.landmine = Self.point(l[0], l[1]) }
        return s
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Float { Float(v.isFinite ? min(hi, max(lo, v)) : lo) }

    /// Keeps points on (or just around) the canvas.
    static func point(_ x: Double, _ y: Double) -> FigSketch.Point { FigSketch.Point(clamp(x, -20, 140), clamp(y, -20, 110)) }
}

extension MoveSpec.Limb {
    func limb() -> FigSketch.Limb? {
        if let r = reach, r.count >= 2 {
            let b = (bend?.count ?? 0) >= 2 ? (bend ?? [0, 10]) : [0, 10]
            return .reach(MoveSpec.point(r[0], r[1]), bend: FigSketch.Point(MoveSpec.clamp(b[0], -40, 40), MoveSpec.clamp(b[1], -40, 40)))
        }
        if let a = angles, a.count >= 2 { return .angles(MoveSpec.clamp(a[0], -360, 360), MoveSpec.clamp(a[1], -360, 360)) }
        return nil
    }
}

extension MoveSpec.PoseSpec {
    func pose() -> FigSketch.Pose? {
        guard hip.count >= 2, let a = arm.limb(), let l = leg.limb() else { return nil }
        return FigSketch.Pose(hip: MoveSpec.point(hip[0], hip[1]), lean: MoveSpec.clamp(lean, -360, 360),
                              arms: [a, farArm?.limb() ?? a], legs: [l, farLeg?.limb() ?? l], gear: FigSketch.Gear(gear) ?? .none)
    }
}

extension MoveSpec.PropSpec {
    func prop() -> FigSketch.Prop? {
        let p = points.map { MoveSpec.clamp($0, -20, 140) }
        typealias P = FigSketch.Point
        switch type.lowercased() {
        case "bench" where p.count >= 3: return .bench(min(p[0], p[1]), max(p[0], p[1]), p[2])
        case "incline" where p.count >= 4: return .incline(P(p[0], p[1]), P(p[2], p[3]))
        case "pad" where p.count >= 4: return .pad(P(p[0], p[1]), P(p[2], p[3]))
        case "pullbar" where p.count >= 2: return .pullBar(P(p[0], p[1]))
        case "dipbar" where p.count >= 2: return .dipBar(P(p[0], p[1]))
        case "box" where p.count >= 4: return .box(p[0], p[0] + max(2, p[2]), p[1])
        case "wall" where p.count >= 1: return .wall(p[0])
        default: return nil
        }
    }
}

// MARK: - The stick figure

/// Seen from its right side: x forward (0 to 120), y down with the floor at 92. Angles from straight down (90 forward,
/// 180 up); a lean of 90 is face down, −90 on the back.
struct FigSketch {
    typealias Point = SIMD2<Float>

    enum Limb {
        /// Reach for a point; the offset from the shoulder or hip says which way the elbow or knee bends.
        case reach(Point, bend: Point)
        /// Fixed angles of the upper and lower part.
        case angles(Float, Float)
    }

    enum Gear: String {
        case none, barbell, dumbbells, dumbbell, kettle, backBar, hipBar, wheel, handle
        init?(_ name: String?) {
            switch name?.lowercased().replacingOccurrences(of: "_", with: "") {
            case "none": self = .none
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

    enum Prop {
        case bench(Float, Float, Float)                  // from x, to x, height of the top
        case incline(Point, Point), pad(Point, Point)
        case pullBar(Point), dipBar(Point)
        case box(Float, Float, Float)                    // from x, to x, height of the top
        case wall(Float)
    }

    /// Arms and legs: the near one (its right) first.
    struct Pose { var hip: Point; var lean: Float; var arms: [Limb]; var legs: [Limb]; var gear = Gear.none }
    /// Seen from the front, for arms that go out to the sides.
    struct Front { var abduct: Float; var elbow: Float = 8; var side: Float = 0; var gear = Gear.dumbbells; var oneArm = false }

    var frames: [Pose] = []
    var front: [Front] = []
    var props: [Prop] = []
    var cable: Point?
    var landmine: Point?
    var seconds: Float = 2.6
    /// Goes round through the poses instead of back and forth.
    var cycle = false
    /// Quick up, slow down.
    var slowDown = false

    static let floor: Float = 92, trunk: Float = 26, arm: (Float, Float) = (14, 13), leg: (Float, Float) = (19.5, 19.5)

    static func angle(_ v: Point) -> Float { deg(atan2(v.x, v.y)) }
    static func wrap(_ a: Float) -> Float {
        let x = a.truncatingRemainder(dividingBy: 360)
        return x > 180 ? x - 360 : (x <= -180 ? x + 360 : x)
    }
    private static func far(_ a: Point, _ b: Point) -> Float { let d = a - b; return (d * d).sum().squareRoot() }
    private static func way(_ a: Float) -> Point { Point(sin(rad(a)), cos(rad(a))) }

    /// How far a joint may bend: an elbow folds the forearm forward and up, a knee the shin back.
    private static func allowed(elbow: Bool) -> ClosedRange<Float> { elbow ? -8...165 : -165...8 }
    private static func excess(_ bend: Float, elbow: Bool) -> Float {
        let r = allowed(elbow: elbow)
        return max(0, max(r.lowerBound - bend, bend - r.upperBound))
    }
    private static func bend(_ root: Point, _ mid: Point, _ end: Point) -> Float { wrap(angle(end - mid) - angle(mid - root)) }

    /// Where a limb's middle joint and end are.
    static func solve(_ l: Limb, from root: Point, elbow: Bool) -> (Point, Point) {
        let (l1, l2) = elbow ? arm : leg
        switch l {
        case .angles(let a, let b):
            let mid = root + way(a) * l1
            return (mid, mid + way(b) * l2)
        case .reach(let target, let hint):
            var to = target - root
            var d = (to * to).sum().squareRoot()
            if d < 0.001 { to = Point(0, 1); d = 1 }
            let u = to / d, dist = min(max(d, abs(l1 - l2) + 0.01), (l1 + l2) * 0.999)
            let end = root + u * dist
            let along = (l1 * l1 + dist * dist - l2 * l2) / (2 * dist)
            let out = max(0, l1 * l1 - along * along).squareRoot()
            let side = Point(-u.y, u.x) * out
            let a = root + u * along + side, b = root + u * along - side
            // Anatomy first: a joint only bends one way. Then the way that was asked for.
            let ba = bend(root, a, end), bb = bend(root, b, end)
            let ea = excess(ba, elbow: elbow), eb = excess(bb, elbow: elbow)
            if ea == 0 && eb == 0 { return ((elbow ? ba >= bb : ba <= bb) ? a : b, end) }
            if ea != eb { return (ea < eb ? a : b, end) }
            return (far(a, root + hint) <= far(b, root + hint) ? a : b, end)
        }
    }

    /// Bends joints with fixed angles back into their natural range (a pose might fold one the wrong way).
    func repaired() -> FigSketch {
        func fix(_ l: Limb, elbow: Bool) -> Limb {
            guard case .angles(let a, let b) = l else { return l }
            let bend = Self.wrap(b - a), range = Self.allowed(elbow: elbow)
            if range.contains(bend) { return l }
            let size = min(abs(bend), elbow ? range.upperBound : -range.lowerBound)
            return .angles(a, elbow ? a + size : a - size)
        }
        var s = self
        for i in s.frames.indices {
            s.frames[i].arms = s.frames[i].arms.map { fix($0, elbow: true) }
            s.frames[i].legs = s.frames[i].legs.map { fix($0, elbow: false) }
        }
        return s
    }

    /// A pose with its joints placed.
    struct Joints {
        var hip = Point(), shoulder = Point(), head = Point()
        var elbow = [Point(), Point()], hand = [Point(), Point()], knee = [Point(), Point()], foot = [Point(), Point()]

        init(_ p: Pose) {
            let up = Point(sin(rad(p.lean)), -cos(rad(p.lean)))
            hip = p.hip; shoulder = p.hip + up * FigSketch.trunk; head = shoulder + up * 10.5
            for s in 0..<2 {
                (elbow[s], hand[s]) = FigSketch.solve(p.arms[s], from: shoulder, elbow: true)
                (knee[s], foot[s]) = FigSketch.solve(p.legs[s], from: hip, elbow: false)
            }
        }
    }

    /// Things a real body can't do, in words Claude can act on: joints bent the wrong way, hands or feet out of reach,
    /// anything under the floor.
    func problems() -> [String] {
        var out: [String] = []
        func note(_ s: String) { if !out.contains(s) { out.append(s) } }
        for (i, p) in frames.enumerated() {
            let j = Joints(p), label = "frame \(i + 1)"
            for (s, side) in ["near", "far"].enumerated() {
                for elbow in [true, false] {
                    let root = elbow ? j.shoulder : j.hip, mid = elbow ? j.elbow[s] : j.knee[s], end = elbow ? j.hand[s] : j.foot[s]
                    let limb = elbow ? p.arms[s] : p.legs[s], long = elbow ? Self.arm.0 + Self.arm.1 : Self.leg.0 + Self.leg.1
                    if case .reach(let target, _) = limb, Self.far(target, root) > long + 3 { note("\(side) \(elbow ? "hand" : "foot") can't reach its point in \(label)") }
                    let b = Self.bend(root, mid, end)
                    if Self.excess(b, elbow: elbow) > 3 {
                        let backwards = elbow ? b < 0 : b > 0
                        note("\(side) \(elbow ? "elbow" : "knee") \(backwards ? "bends backwards" : "folds too far") (\(Int(b.rounded()))°) in \(label)")
                    }
                    if max(mid.y, end.y) > 95 { note("\(side) \(elbow ? "hand" : "foot") goes through the floor in \(label)") }
                }
            }
            if max(j.hip.y, j.head.y) > 95 { note("body goes through the floor in \(label)") }
        }
        return out
    }
}
