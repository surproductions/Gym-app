import Foundation

// Turns a stick figure's poses into a movement of the real figure. The drawing's proportions aren't a person's, so its
// joint angles are what counts: they go onto the real body, the whole body shifts until the feet, the hands or the back
// are where they rest, and whatever the hands hold stays clear of it.

extension FigSketch {
    /// The movement for the figure. The id must be the exercise's own.
    func move(id: String) -> FigMove? {
        guard frames.count > 1 || front.count > 1 else { return nil }
        return (frames.count > 1 ? SketchBody(facing()).move() : frontMove()).named(id)
    }

    /// The time a repetition is spread over, and the way through its poses.
    fileprivate func timed(sweep: Float = 0, pace: Float = 0, _ path: @escaping (Float) -> FigPose) -> FigMove {
        if cycle { return .cycle(seconds: max(0.9, seconds, sweep / 75), path) }
        // Nobody swings a joint all the way in no time: the further it turns, all in all and from one moment to the next,
        // the longer it takes.
        let t = max(1.6, seconds, 1.3 + sweep / 92, pace / 170)
        return slowDown ? .rep(out: t * 0.24, hold: t * 0.08, back: t * 0.56, rest: t * 0.12, path)
                        : .rep(out: t * 0.40, hold: t * 0.10, back: t * 0.38, rest: t * 0.12, path)
    }

    /// Smoothly through values at evenly spaced moments, never past them. `x` counts moments.
    fileprivate static func between(_ k: [SIMD32<Float>], _ x: Float, round: Bool) -> SIMD32<Float> {
        let n = k.count
        func at(_ i: Int) -> SIMD32<Float> { round ? k[((i % n) + n) % n] : k[min(n - 1, max(0, i))] }
        let i = round ? Int(x.rounded(.down)) : min(n - 2, max(0, Int(x.rounded(.down))))
        let t = x - Float(i), a = at(i), b = at(i + 1), d = b - a
        func slope(_ before: SIMD32<Float>, _ after: SIMD32<Float>) -> SIMD32<Float> {
            let both = before * after
            var s = (both * 2) / (before + after)
            s.replace(with: 0, where: both .<= 0.000001)
            return s
        }
        let m0 = slope(a - at(i - 1), d), m1 = slope(d, at(i + 2) - b)
        let t2 = t * t, t3 = t2 * t
        return a * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + t) + b * (3 * t2 - 2 * t3) + m1 * (t3 - t2)
    }

    // MARK: The other way round

    /// Someone drawn on their front whose arms would have to reach behind them is really on their back.
    private func facing() -> FigSketch {
        let other = mirrored()
        return other.strain + 40 < strain ? other : self
    }

    /// How far shoulders and hips are turned past what they can do, over all poses.
    private var strain: Float {
        var sum: Float = 0
        for p in frames {
            let q = Joints(p)
            for k in 0..<2 {
                var arm = Self.wrap(Self.angle(q.elbow[k] - q.shoulder) + p.lean)
                if arm < -110 { arm += 360 }
                let leg = Self.wrap(Self.angle(q.knee[k] - q.hip) + p.lean)
                sum += max(0, -35 - leg) + max(0, leg - 140)
                // Hands on a bar behind the neck say nothing.
                if p.gear != .backBar && p.gear != .hipBar { sum += max(0, -60 - arm) + max(0, arm - 185) }
            }
        }
        return sum / Float(max(1, frames.count))
    }

    private func mirrored() -> FigSketch {
        func flip(_ p: Point) -> Point { Point(120 - p.x, p.y) }
        func flip(_ l: Limb) -> Limb {
            switch l {
            case .reach(let p, let b): return .reach(flip(p), bend: Point(-b.x, b.y))
            case .angles(let a, let b): return .angles(-a, -b)
            }
        }
        var s = self
        for i in s.frames.indices {
            s.frames[i].hip = flip(s.frames[i].hip); s.frames[i].lean *= -1
            s.frames[i].arms = s.frames[i].arms.map { flip($0) }; s.frames[i].legs = s.frames[i].legs.map { flip($0) }
        }
        s.props = s.props.map { prop in
            switch prop {
            case .bench(let a, let b, let y): return .bench(120 - b, 120 - a, y)
            case .box(let a, let b, let y): return .box(120 - b, 120 - a, y)
            case .incline(let a, let b): return .incline(flip(a), flip(b))
            case .pad(let a, let b): return .pad(flip(a), flip(b))
            case .pullBar(let p): return .pullBar(flip(p))
            case .dipBar(let p): return .dipBar(flip(p))
            case .wall(let x): return .wall(120 - x)
            }
        }
        s.cable = cable.map { flip($0) }; s.landmine = landmine.map { flip($0) }
        return s.repaired()
    }

    // MARK: Seen from the front

    private func frontMove() -> FigMove {
        let f = front, keys = f.map { p -> SIMD32<Float> in
            var v = SIMD32<Float>(repeating: 0)
            v[0] = p.abduct; v[1] = p.elbow; v[2] = p.side
            return v
        }
        let gear = f[0].gear, one = f[0].oneArm, last = Float(f.count - 1), bend = f.map(\.side)
        let bends = (bend.max() ?? 0) - (bend.min() ?? 0) > 8, lift = (f.map(\.abduct).max() ?? 0) > 45
        var m = timed { u in
            let v = Self.between(keys, u * last, round: false)
            return FigMoves.stand.with { p in
                p.side = v[2]; p.legs.at = Vec(13, 0, -2.5)
                if gear == .barbell {
                    // A bar slides up the front of the body, led by the elbows.
                    let up = ramp(v[0], 10, 86), y = mix(79.5, 119, up)
                    FigMoves.onBar(&p, 23, Vec(0, y, FigMoves.mix3(17.5, 18.5, 21, up)), elbows: mix(Vec(1, 0, -0.3), Vec(1, 0.6, 0.1), up), wrist: mix(4, -8, up))
                    return
                }
                var a = FigArm()
                a.raise = max(9, v[0]); a.plane = 80; a.elbow = max(5, abs(v[1])); a.toward = Vec(cos(rad(v[0])), sin(rad(v[0])), 0.25)
                // Forearms that hang down from raised elbows.
                if v[1] < -5 { a.toward = Vec(cos(rad(v[0])), -sin(rad(v[0])), 0.25) }
                a.turn = -80 * ramp(v[0], 20, 70); a.fist = gear == .none ? 0.35 : 1; a.wrist = 3
                if gear == .handle && one {
                    // The cable comes from the other side, in front of the legs.
                    a.raise = max(17, v[0]); a.plane = mix(8, 76, ramp(v[0], 10, 65)); a.toward = Vec(mix(-0.6, 0, ramp(v[0], 10, 86)), 0, 1); a.turn = 0
                }
                if bends && !lift {
                    // Bending to the side: the hand with the weight slides down the leg.
                    a.raise = 11 + max(0, -v[2]) * 0.5; a.plane = 88; a.toward = Vec(0, 0, 1); a.turn = 0; p.tilt = v[2] * 0.12; p.hips.x = -v[2] * 0.12
                }
                p.armR = a; p.armL = a
                if one { FigMoves.handOnHip(&p.armL) }
            }
        }
        m.gear = { g in
            switch gear {
            case .barbell: g.barbell(plate: 15)
            case .dumbbells: g.dumbbells(one ? [1] : [0, 1], size: 5, head: 5.6)
            case .dumbbell, .kettle: g.dumbbells([1])
            case .handle:
                let low = Vec(66, 13, 34)
                if one {
                    g.behind { g.tower(at: Vec(96, 0, 34), height: 196, arm: low, pulled: { st in max(0, (st.grip[1] - low).length - 104) }, facing: Vec(-1, 0, 0)) }
                    g.handle(1); g.cable(from: low) { $0.grip[1] }
                } else {
                    for s in 0..<2 {
                        let x: Float = s == 0 ? 112 : -112, from = Vec(x * 0.8, 13, 6)
                        g.behind { g.tower(at: Vec(x, 0, 6), height: 196, arm: from, pulled: { st in max(0, (st.grip[s] - from).length - 40) }, facing: Vec(-x, 0, 0)) }
                        g.handle(s); g.cable(from: from) { $0.grip[s] }
                    }
                }
            default: break
            }
        }
        return m.seen(-16, swing: 22)
    }
}

/// The stick figure on the real body, in its middle plane: x forward, y up, in centimetres.
private struct SketchBody {
    typealias P = SIMD2<Float>
    typealias Key = SIMD32<Float>
    enum Hand { case free, bar, dip, chair, flat, tap, wall, held, forearm, head }
    enum Foot { case free, planted, stepping, kneeling }
    enum Rest { case none, back, front, seat, recline, prone, slope }

    // Lengths of the real body: hips to shoulders, shoulder to elbow, elbow to a held bar, shoulder to a flat palm, hip to
    // ankle, hip to knee, knee to ankle.
    static let trunk: Float = 45.27, upper: Float = 27.9, fore: Float = 36.1, flat: Float = 57.6, leg: Float = 86.1, thigh: Float = 42.07, shin: Float = 44.28
    /// Where the pages of a key are: one value, or one for each side.
    static let lean = 0, hipX = 1, hipY = 2, raise = 3, elbow = 5, flex = 7, knee = 9, heel = 11, footX = 13, footY = 15, handX = 17, handY = 19

    let s: FigSketch
    /// The poses as drawn, and how many moments of the movement are worked out from them.
    let j: [FigSketch.Joints]
    let n: Int, m: Int
    /// Everything about each moment.
    var f: [Key] = []

    var hands = [Hand.free, .free], feet = [Foot.free, .free]
    var rest = Rest.none, restTop: Float = 0
    /// The shoulders stay on something while the hips move (a hip thrust).
    var bridge = false, bridgeTop: Float = 0
    /// One straight line from the ankles to the shoulders, on hands and toes, and how far the heels tip over the toes: the
    /// body rolls forward a little on the way down.
    var plank = false
    var tips: [Float] = []
    /// Hips and shoulders at each moment, how much of the trunk's lean is the spine rounding, the fixed spots of feet and
    /// hands and what they are on.
    var hip: [P] = [], top: [P] = [], curl: [Float] = []
    var spot = [P(), P()], palm = [P(), P()]
    var spotTop: [Float?] = [nil, nil], palmTop: [Float?] = [nil, nil]
    /// Feet that come and go, at each moment: the ankle, how far the toes hang down and the heel is lifted.
    var steps: [[Step]] = [[], []]
    struct Step { var ankle = P(), tip: Float = 0, heel: Float = 0 }
    /// Where the shoulder blades lie on the edge of a bench, or the shoulders on the floor, and how far up from the hips
    /// that is.
    var blades = P()
    var blade: Float { bridgeTop > 0 ? 36 : Self.trunk }

    static func way(_ lean: Float) -> P { P(sin(rad(lean)), cos(rad(lean))) }
    /// Down is 0, forward 90.
    static func down(_ a: Float) -> P { P(sin(rad(a)), -cos(rad(a))) }
    static func long(_ v: P) -> Float { (v * v).sum().squareRoot() }
    static func dot(_ a: P, _ b: P) -> Float { (a * b).sum() }
    /// From the spot under the ankle to the ankle, with the heel lifted.
    static func ankle(_ heel: Float) -> P {
        let c = cos(rad(heel)), d = sin(rad(heel))
        return P(13.68 - 13.68 * c + 5.88 * d, 3.67 + 5.88 * c + 13.68 * d)
    }

    init(_ sketch: FigSketch) {
        s = sketch
        n = sketch.frames.count
        m = sketch.cycle ? min(56, max(32, n * 8)) : min(49, max(25, (n - 1) * 12 + 1))
        j = sketch.frames.map(FigSketch.Joints.init)
        touch()
        spread()
        settle()
        if hands.contains(.wall) {
            // Room for the face in front of a wall.
            var need: Float = 0
            for i in 0..<m {
                let along = Self.way(lean(i)), face: Float = 33 * along.x + 12.5 * along.y
                need = max(need, top[i].x + face + 2)
            }
            for k in 0..<2 where hands[k] == .wall { palm[k].x = max(palm[k].x, need) }
        }
    }

    // MARK: Angles

    /// Joint angles in each pose as drawn.
    private func keys() -> [Key] {
        var out: [Key] = []
        for i in 0..<n {
            let q = j[i], lean = s.frames[i].lean
            var v = Key(repeating: 0)
            func turn(_ d: SIMD2<Float>, _ at: Int) -> Float {
                var x = FigSketch.angle(d) + lean
                if let last = out.last { x += 360 * ((last[at] - x) / 360).rounded() } else { x = FigSketch.wrap(x); if x < -110 { x += 360 } }
                return x
            }
            v[Self.lean] = lean; v[Self.hipX] = q.hip.x; v[Self.hipY] = q.hip.y
            for k in 0..<2 {
                let up = q.elbow[k] - q.shoulder, low = q.hand[k] - q.elbow[k], th = q.knee[k] - q.hip, sh = q.foot[k] - q.knee[k]
                v[Self.raise + k] = turn(up, Self.raise + k)
                v[Self.elbow + k] = min(150, max(3, FigSketch.wrap(FigSketch.angle(low) - FigSketch.angle(up))))
                v[Self.flex + k] = turn(th, Self.flex + k)
                v[Self.knee + k] = min(148, max(2, -FigSketch.wrap(FigSketch.angle(sh) - FigSketch.angle(th))))
                // The heel comes up when the shin leans far forward, or when the whole foot is drawn higher.
                var rise = max(0, min(76, (-FigSketch.angle(sh) - 40) * 2))
                if feet[k] == .planted, let on = surface(q.foot[k]) { rise = max(rise, min(40, max(0, on.0 - q.foot[k].y - 0.6) * 22)) }
                v[Self.heel + k] = rise
                v[Self.footX + k] = q.foot[k].x; v[Self.footY + k] = q.foot[k].y
                v[Self.handX + k] = q.hand[k].x; v[Self.handY + k] = q.hand[k].y
            }
            out.append(v)
        }
        return out
    }

    /// The moments between the poses.
    private mutating func spread() {
        let k = keys(), last = Float(n - 1)
        f = (0..<m).map { i in
            let x = s.cycle ? Float(i) / Float(m) * Float(n) : Float(i) / Float(m - 1) * last
            var v = FigSketch.between(k, x, round: s.cycle)
            let a = min(n - 1, Int(x)), b = s.cycle ? (a + 1) % n : min(n - 1, a + 1), t = x - Float(a)
            for q in 0..<2 where feet[q] == .stepping {
                let r0 = j[a].foot[q] - j[a].hip, r1 = j[b].foot[q] - j[b].hip, turned = FigSketch.wrap(FigSketch.angle(r1) - FigSketch.angle(r0))
                guard abs(turned) > 60 else { continue }
                // A leg that swings a long way goes around the hip, not straight through it.
                let w = ramp(t, 0, 1), g = rad(FigSketch.angle(r0) + turned * w), l = mix(Self.long(r0), Self.long(r1), w)
                v[Self.footX + q] = v[Self.hipX] + sin(g) * l; v[Self.footY + q] = v[Self.hipY] + cos(g) * l
            }
            return v
        }
    }

    private func at(_ i: Int, _ what: Int, _ k: Int = 0) -> Float { f[i][what + k] }
    private func lean(_ i: Int) -> Float { f[i][Self.lean] }
    /// The mean lean of the poses.
    private var meanLean: Float { s.frames.map(\.lean).reduce(0, +) / Float(n) }

    /// From hip to ankle, as long as a real leg makes it.
    private func reachOfLeg(_ k: Int, _ i: Int) -> P {
        if feet[k] == .free {
            let q = at(i, Self.flex, k) - lean(i)
            return Self.down(q) * Self.thigh + Self.down(q - at(i, Self.knee, k)) * Self.shin
        }
        if plank { return Self.way(lean(i)) * -Self.leg }
        let v = P(at(i, Self.footX, k) - at(i, Self.hipX), at(i, Self.hipY) - at(i, Self.footY, k)), l = max(0.1, Self.long(v))
        return v / l * (min(1, l / 38.1) * Self.leg)
    }
    /// From shoulder to hand, 1 being a straight arm.
    private func reachOfArm(_ k: Int, _ i: Int) -> P {
        let d = Self.way(lean(i)) * FigSketch.trunk
        let v = P(at(i, Self.handX, k) - at(i, Self.hipX) - d.x, at(i, Self.hipY) - d.y - at(i, Self.handY, k)), l = max(0.1, Self.long(v))
        return v / l * min(1, l / 26.6)
    }

    /// The shoulder comes along with a raised arm: forward at first, then up.
    private func girdle(_ k: Int, _ i: Int) -> P {
        let r = at(i, Self.raise, k), d = Self.way(lean(i))
        guard r > 0 else { return P() }
        return P(d.y, -d.x) * (3.9 * sin(rad(min(200, r))) * ramp(r, 10, 70)) + d * (8.8 * ramp(r, 30, 170))
    }

    // MARK: What touches what

    /// The height on the page of what a point is on, and its real height.
    private func surface(_ p: SIMD2<Float>, slack: Float = 5) -> (Float, Float)? {
        for prop in s.props {
            switch prop {
            case .bench(let a, let b, let y) where p.x > a - 4 && p.x < b + 4 && abs(p.y - y) < slack: return (y, 44)
            case .box(let a, let b, let y) where p.x > a - 4 && p.x < b + 4 && abs(p.y - y) < slack: return (y, min(76, max(12, (92 - y) * 2.2)))
            default: continue
            }
        }
        return p.y > 86 ? (FigSketch.floor, 0) : nil
    }

    private func roam(_ p: [SIMD2<Float>]) -> Float {
        var most: Float = 0
        for a in p { for b in p { most = max(most, Self.long(a - b)) } }
        return most
    }

    /// How far a point is from a line between two others.
    private func gap(_ p: P, _ a: P, _ b: P) -> Float {
        let d = b - a, t = max(0, min(1, Self.dot(p - a, d) / max(0.01, Self.dot(d, d))))
        return Self.long(p - a - d * t)
    }

    private mutating func touch() {
        let hips = j.map(\.hip), shoulders = j.map(\.shoulder), leans = s.frames.map(\.lean), lean = meanLean
        // Lying or sitting on something.
        if roam(hips) < 3.5 {
            var board = false
            for case .incline(let a, let b) in s.props where gap(hips[0], a, b) < 11 || gap((hips[0] + shoulders[0]) / 2, a, b) < 9 { board = true }
            let under = hips.map { surface($0 + SIMD2(0, 4), slack: 6.5) }
            if board {
                rest = lean > 20 ? .prone : ((leans.min() ?? 0) < -98 ? .slope : .recline)
                restTop = 46
            } else if under.allSatisfy({ $0 != nil }) {
                rest = abs(lean) <= 60 ? .seat : (lean < 0 ? .back : .front)
                restTop = under[0]?.1 ?? 0
                if rest == .seat && restTop > 0 && (leans.min() ?? 0) < -18 && (leans.max() ?? 0) < -10 { rest = .recline }
            }
        }
        // (flat on the floor, drawn shoulders may slide a little: real ones don't)
        if rest == .none, lean < -40, roam(shoulders) < (lean < -75 && shoulders.allSatisfy { $0.y > 82 } ? 9 : 4.5), let on = surface(shoulders[0] + SIMD2(0, 4), slack: 7) { bridge = true; bridgeTop = on.1 == 0 ? 0 : 40 }

        for k in 0..<2 {
            let foot = j.map { $0.foot[k] }, kn = j.map { $0.knee[k] }, hand = j.map { $0.hand[k] }, el = j.map { $0.elbow[k] }
            let shin = (0..<n).map { FigSketch.angle(foot[$0] - kn[$0]) }
            let bent = (0..<n).map { -FigSketch.wrap(shin[$0] - FigSketch.angle(kn[$0] - j[$0].hip)) }
            let on = foot.map { surface($0) }
            let knees = (0..<n).map { i in surface(kn[i], slack: 6) ?? (kn[i].y > 83 ? (FigSketch.floor, 0) : nil) }
            if rest == .none, !bridge, bent.allSatisfy({ $0 > 25 }), knees.allSatisfy({ $0 != nil }), shin.allSatisfy({ abs($0) > 50 }), roam(kn) < 6 {
                feet[k] = .kneeling; spotTop[k] = knees[0]?.1
            } else if rest == .slope || rest == .prone {
                // Hooked under the rollers, or on the toes behind the bench.
                feet[k] = .planted; spotTop[k] = 0
            } else if rest != .none && shin.allSatisfy({ abs($0) > 70 }) {
                feet[k] = .free
            } else if on.allSatisfy({ $0 != nil }) && roam(foot) < 2.6 {
                feet[k] = .planted; spotTop[k] = on[0]?.1
            } else if on.contains(where: { $0 != nil }) && rest == .none { feet[k] = .stepping }

            // The hands.
            let level = lean > 40 && rest == .none && !bridge
            let near = (0..<n).map { Self.long(hand[$0] - j[$0].head) }, folded = (0..<n).allSatisfy { Self.long(hand[$0] - j[$0].shoulder) < 17 }
            if s.frames[0].gear == .none, folded, (near.min() ?? 99) < 10.5, (near.max() ?? 99) < 14.5 { hands[k] = .head; continue }
            if level, lean < 112, (0..<n).allSatisfy({ hand[$0].y > 84 && el[$0].y > 82 }) { hands[k] = .forearm; palmTop[k] = 0; continue }
            let down = hand.map { surface($0, slack: 4) }
            if roam(hand) > (bridge ? 6 : 2.2) {
                if level, down.contains(where: { $0?.1 == 0 }), s.frames[0].gear == .none { hands[k] = .tap; palmTop[k] = 0 }
                continue
            }
            var kind = Hand.free
            for prop in s.props {
                if case .pullBar(let b) = prop, Self.long(b - hand[0]) < 8 { kind = .bar }
                if case .dipBar(let b) = prop, Self.long(b - hand[0]) < 8 {
                    // With level forearms it's the stand for knee raises: the arms rest on pads.
                    let level = (0..<n).allSatisfy { abs(FigSketch.wrap(FigSketch.angle(hand[$0] - el[$0]) - 90)) < 35 }
                    kind = level ? .chair : .dip
                }
                if case .wall(let x) = prop, abs(x - hand[0].x) < 6 { kind = .wall }
            }
            if kind == .free, let on = down[0], s.frames[0].gear == .none || k == 1 {
                // Something above the shoulders is hung from, not leaned on.
                if hand[0].y < shoulders[0].y - 6 { kind = .bar } else { kind = .flat; palmTop[k] = on.1 }
            }
            if kind == .free && roam(hips) > 5 && roam(shoulders) > 5 { kind = .held }
            hands[k] = kind
        }
        let propped = hands.contains { [Hand.flat, .tap, .forearm].contains($0) }
        plank = rest == .none && !bridge && propped && leans.allSatisfy { $0 > 40 && $0 < 112 } && feet.allSatisfy { $0 == .planted }
        if plank {
            for q in j { for k in 0..<2 where abs(FigSketch.wrap(FigSketch.angle(q.foot[k] - q.hip) + s.frames[0].lean)) > 40 { plank = false } }
        }
    }

    // MARK: Finding where the body is

    private mutating func settle() {
        curl = [Float](repeating: 0, count: m)
        for i in 0..<m {
            hip.append(P((at(i, Self.hipX) - j[0].hip.x) * 2.3, (92 - at(i, Self.hipY)) * 2.4))
            top.append(hip[i] + Self.way(lean(i)) * Self.trunk)
        }
        let standing = [0, 1].filter { feet[$0] == .planted || feet[$0] == .kneeling }, holding = [0, 1].filter { ![.free, .head].contains(hands[$0]) }
        if plank { line(holding) } else if rest != .none { lie(standing) } else { stand(standing, holding); brace(standing) }
        if standing.isEmpty && holding.isEmpty && rest == .none && !bridge { step() }
        balance(standing, free: holding.isEmpty)
        for k in 0..<2 where feet[k] == .stepping { wander(k) }

        // Sitting up from the floor rounds the back; the hips stay down longer.
        let leans = s.frames.map(\.lean), low = leans.min() ?? 0, high = leans.max() ?? 0
        if (rest == .back || rest == .slope || rest == .seat && restTop == 0) && low < -75 && high - low > 12 {
            for i in 0..<m { curl[i] = min(52, max(0, lean(i) - low) * 0.85) }
        }
        // So does pulling the ribs down to the hips while kneeling.
        if feet[0] == .kneeling && (s.cable?.y ?? 50) < 20 && high - low > 20 && low > -30 {
            for i in 0..<m { curl[i] = min(60, max(0, lean(i) - low)) }
        }
        // The head goes past a bar, not through it.
        if hands.contains(.bar), standing.isEmpty {
            for i in 0..<m {
                let k = hands[0] == .bar ? 0 : 1, face = top[i] + Self.way(lean(i)) * 25
                let near = 1 - ramp(abs(face.y - palm[k].y), 9, 31), back = palm[k].x - 19.5 - face.x
                let shift = min(0, back) * near
                hip[i].x += shift; top[i].x += shift
            }
        }
        // Hanging high enough for the feet to clear the floor.
        var lift: Float = 0
        if standing.isEmpty, !holding.isEmpty, holding.allSatisfy({ palmTop[$0] == nil }), !feet.contains(.stepping) {
            var least = Float.infinity
            for i in 0..<m { for k in 0..<2 { least = min(least, hip[i].y + reachOfLeg(k, i).y, hip[i].y - 10) } }
            lift = 27 - least
        }
        // In the middle of the picture.
        let from = !standing.isEmpty ? standing.map { spot[$0].x }.reduce(0, +) / Float(standing.count) + 2.5 : (holding.isEmpty ? hip[0].x : palm[holding[0]].x)
        let shift = rest == .prone || rest == .slope ? P() : P(-from, lift)
        for i in 0..<m { hip[i] += shift; top[i] += shift }
        for k in 0..<2 { spot[k].x += shift.x; palm[k] += shift; for i in steps[k].indices { steps[k][i].ankle += shift } }
        blades += shift
    }

    /// From the hip to where the leg rests: the spot under the ankle, or the knee.
    private func footing(_ i: Int, _ k: Int) -> P {
        if feet[k] == .kneeling { return Self.down(at(i, Self.flex, k) - lean(i)) * Self.thigh }
        return reachOfLeg(k, i) - Self.ankle(at(i, Self.heel, k))
    }

    /// A straight body on hands and toes: how high the shoulders are says everything.
    private mutating func line(_ holding: [Int]) {
        let k = holding.first ?? 0, foot = spotTop[0] ?? 0, floor = palmTop[k] ?? 0, long: Float = 130.9
        let press = pushes(k), high = (0..<m).map { press ? Self.long(reachOfArm(k, $0)) * 57.4 : -reachOfArm(k, $0).y * Self.flat }, most = high.max() ?? 0
        for i in 0..<m {
            var y = floor + (hands[k] == .forearm ? 34.2 : min(press ? 57.4 : 55.8, max(press ? (foot > 0 ? 25 : 23) : 19, high[i])))
            if hands.contains(.tap) { y = floor + 55.5 }
            tips.append(!press ? 75 : (floor > 0 ? 58 : mix(70, 87, ramp(most - high[i], 0, 34))))
            let ankle = P(-13.68, foot) + Self.ankle(tips[i])
            let dy = min(long * 0.96, max(-long * 0.5, y - ankle.y)), d = P((long * long - dy * dy).squareRoot(), dy) / long
            hip[i] = ankle + d * 85.6; top[i] = ankle + d * long
        }
        for q in 0..<2 {
            spot[q] = P(-13.68, foot)
            var c: Float = 0
            for i in 0..<m { c += top[i].x + (hands[q] == .forearm ? 35.5 : (hands[q] == .tap ? 4 : reachOfArm(q, i).x * Self.flat)) }
            palm[q] = P(c / Float(m), palmTop[q] ?? 0)
            // In a push-up the hands stand where straight arms put them at the top.
            if hands[q] == .flat, pushes(q), let i = (0..<m).max(by: { high[$0] < high[$1] }) {
                let off = max(-14, min(8, reachOfArm(q, i).x * Self.flat * 0.5))
                palm[q].x = top[i].x + (floor > 0 ? max(off, 5) : (foot > 0 ? min(off, -5) : off))
            }
        }
        // Straight arms at the top need the hands under the shoulders.
        for q in holding where hands[q] == .flat {
            for i in 0..<m {
                let v = palm[q] - top[i], out = Self.long(v) - Self.flat
                if out > 0 { palm[q].x -= (v.x > 0 ? 1 : -1) * min(abs(v.x), out * Self.long(v) / max(6, abs(v.x))) }
            }
        }
    }

    /// A hand that the arm bends and stretches over, as in a push-up.
    private func pushes(_ k: Int) -> Bool {
        let e = (0..<m).map { at($0, Self.elbow, k) }
        return hands[k] == .flat && meanLean > 40 && meanLean < 112 && (e.max() ?? 0) - (e.min() ?? 0) > 30
    }

    /// Lying or sitting: the hips stay.
    private mutating func lie(_ standing: [Int]) {
        switch rest {
        case .back: restTop += 8.6
        case .front: restTop += restTop > 0 ? 14 : 13
        case .prone: restTop = 76
        case .slope: restTop = 60
        default: restTop += 9
        }
        // Legs that hang from a seat need the room.
        if rest == .seat && restTop > 20 {
            var least: Float = 0
            for i in 0..<m { for k in 0..<2 where feet[k] == .free { least = min(least, reachOfLeg(k, i).y) } }
            restTop = max(restTop, 17 - least)
        }
        for i in 0..<m {
            if rest == .prone { f[i][Self.lean] = 52 } else if rest == .front { f[i][Self.lean] = min(84, lean(i)) }
            hip[i] = P(rest == .prone ? -23 : (rest == .slope ? -4 : hip[i].x), restTop); top[i] = hip[i] + Self.way(lean(i)) * Self.trunk
        }
        for k in standing {
            var c: Float = 0
            for i in 0..<m { c += hip[i].x + footing(i, k).x }
            spot[k] = P(c / Float(m), spotTop[k] ?? 0)
            let on = spot[k].y + 9.55 - restTop, far = (max(0, Self.leg * Self.leg - on * on)).squareRoot() * 0.99
            if rest == .prone { spot[k] = P(-52, 0); for i in 0..<m { f[i][Self.heel + k] = 34 } }
            else if rest == .slope { spot[k] = P(46, 36) }
            else { spot[k].x = hip[0].x + min(far, max(rest == .back ? 14 : 33, spot[k].x - hip[0].x)) }
        }
        for k in 0..<2 where ![Hand.free, .head].contains(hands[k]) {
            let long = [Hand.flat, .wall, .tap].contains(hands[k]) ? Self.flat : 63.7
            var c = P(), far: Float = 0
            for i in 0..<m { c += top[i] + reachOfArm(k, i) * long }
            palm[k] = P(c.x / Float(m), palmTop[k] ?? c.y / Float(m))
            for i in 0..<m { far = max(far, Self.long(palm[k] - top[i])) }
            // A hand that can't stay there isn't holding on to anything.
            if far > long + 1.5 { hands[k] = .free }
        }
    }

    /// Standing, kneeling, hanging or holding on: fixed feet and hands carry the body.
    private mutating func stand(_ standing: [Int], _ holding: [Int]) {
        let count = Float(m)
        // A hand propped behind the back pulls the shoulder back, so the arm reaches less far.
        let long: [Float] = (0..<2).map { q in
            let turns = (0..<m).map { at($0, Self.raise, q) }, behind = -(turns.min() ?? 0), above = turns.max() ?? 0
            return [.flat, .wall, .tap].contains(hands[q]) ? Self.flat * (1 - 0.055 * ramp(behind, 5, 45) - 0.034 * ramp(above, 90, 165)) : (Self.upper + Self.fore) * 0.995
        }
        // Nor does it come closer than an arm folds: with the chin over a bar, or deep in a dip.
        let near: [Float] = hands.map { $0 == .bar ? 25 : ($0 == .dip ? 38 : 0) }
        // From the shoulder to a hand that holds on. In a dip the shoulders come forward over the hands on the way down.
        func hold(_ q: Int, _ i: Int) -> P {
            if hands[q] == .chair { return P(38, -26) }
            let r = reachOfArm(q, i)
            return r * long[q] + girdle(q, i) - (hands[q] == .dip ? P(11 * ramp(1 - Self.long(r), 0.05, 0.5), 0) : P())
        }
        // A hand that only touches down in some poses doesn't carry the body.
        let holding = holding.filter { hands[$0] != .tap || hands[1 - $0] == .tap }
        for _ in 0..<60 {
            // Where the fixed things are, from where the body wants them.
            for k in standing {
                var c = P()
                for i in 0..<m { c += hip[i] + footing(i, k) }
                spot[k] = P(c.x / count, (spotTop[k] ?? 0) + (feet[k] == .kneeling ? 5.6 : 0))
            }
            for q in holding {
                var c = P()
                for i in 0..<m { c += top[i] + hold(q, i) }
                palm[q] = P(c.x / count, palmTop[q] ?? c.y / count)
            }
            if bridge {
                var c: Float = 0
                for i in 0..<m { c += (hip[i] + (top[i] - hip[i]) * (blade / Self.trunk)).x }
                blades = P(c / count, bridgeTop + (bridgeTop > 0 ? 8.2 : 7.75))
            }
            // Where the body is, from where those are.
            for i in 0..<m {
                let dip = hands.contains(.dip) ? 12 * ramp(1 - Self.long(reachOfArm(hands[0] == .dip ? 0 : 1, i)), 0.05, 0.5) : 0
                var d = Self.way(lean(i) + dip), h = P(), t = P()
                for k in standing { h += spot[k] - footing(i, k) }
                for q in holding { t += palm[q] - hold(q, i) }
                if !standing.isEmpty { h /= Float(standing.count) }
                if !holding.isEmpty { t /= Float(holding.count) }
                if bridge {
                    // Over a bench the trunk swings level with it; on the floor the legs say how high the hips go.
                    if bridgeTop > 0 { d = Self.way(max(-90, min(-52, lean(i)))) } else if !standing.isEmpty { d = (blades - h) / max(1, Self.long(blades - h)) }
                    hip[i] = blades - d * blade; top[i] = hip[i] + d * Self.trunk
                } else if !standing.isEmpty && !holding.isEmpty {
                    let toward = (t - h) / Self.trunk * 0.5 + d * 0.5
                    d = toward / max(0.1, Self.long(toward))
                    let c = (h + t) / 2
                    hip[i] = c - d * (Self.trunk / 2); top[i] = c + d * (Self.trunk / 2)
                } else if !standing.isEmpty { hip[i] = h; top[i] = h + d * Self.trunk
                } else if !holding.isEmpty { top[i] = t; hip[i] = t - d * Self.trunk
                } else { top[i] = hip[i] + d * Self.trunk }
                // Nothing may be out of reach.
                guard !bridge else { continue }
                for _ in 0..<3 {
                    for k in standing where feet[k] == .planted { pull(i, k) }
                    for q in holding {
                        let v = palm[q] - top[i] - girdle(q, i), l = max(1, Self.long(v))
                        guard l > long[q] || l < near[q] else { continue }
                        top[i] += v * (1 - (l > long[q] ? long[q] : near[q]) / l)
                        let e = top[i] - hip[i], w = e * (1 - Self.trunk / max(1, Self.long(e)))
                        hip[i] += w * 0.5; top[i] -= w * 0.5
                    }
                }
            }
        }
    }

    /// With the shoulders on a bench, the shins are upright at the top.
    private mutating func brace(_ standing: [Int]) {
        guard bridge, bridgeTop > 0 else { return }
        for k in standing { spot[k] = P(blades.x + 70, 0); for i in 0..<m { f[i][Self.heel + k] = 0 } }
    }

    /// Brings the body back within reach of a planted foot.
    private mutating func pull(_ i: Int, _ k: Int) {
        let v = spot[k] + Self.ankle(at(i, Self.heel, k)) - hip[i], l = Self.long(v)
        guard l > Self.leg else { return }
        let w = v * (1 - Self.leg / l)
        hip[i] += w; top[i] += w
    }

    /// Feet that come and go: whichever is on the ground carries the body.
    private mutating func step() {
        var ground = [Float?](repeating: nil, count: n)
        for i in 0..<n {
            for k in 0..<2 where feet[k] == .stepping {
                guard let on = surface(j[i].foot[k]) else { continue }
                let v = P(j[i].foot[k].x - j[i].hip.x, j[i].hip.y - j[i].foot[k].y), l = max(0.1, Self.long(v))
                let y = on.1 + Self.ankle(0).y - v.y / l * min(1, l / 38.1) * Self.leg
                ground[i] = max(ground[i] ?? y, y)
            }
        }
        // In between, the height follows the poses.
        let k = ground.map { y -> Key in var v = Key(repeating: 0); v[0] = y ?? 0; v[1] = y == nil ? 0 : 1; return v }
        for i in 0..<m {
            let x = s.cycle ? Float(i) / Float(m) * Float(n) : Float(i) / Float(m - 1) * Float(n - 1)
            let v = FigSketch.between(k, x, round: s.cycle)
            guard v[1] > 0.99 else { continue }
            top[i].y += v[0] - hip[i].y; hip[i].y = v[0]
        }
    }

    /// Which poses a moment is between, and how far.
    private func between(_ i: Int) -> (a: Int, b: Int, t: Float) {
        let x = s.cycle ? Float(i) / Float(m) * Float(n) : Float(i) / Float(m - 1) * Float(n - 1), a = min(n - 1, Int(x))
        return (a, s.cycle ? (a + 1) % n : min(n - 1, a + 1), x - Float(a))
    }

    /// 0 while a foot is down, 1 while it's in the air.
    private func airborne(_ k: Int, _ i: Int) -> Float {
        let (a, b, t) = between(i), p = j[a].foot[k], q = j[b].foot[k], h0 = surface(p)?.1, h1 = surface(q)?.1
        // From one spot on the ground to another at the same height: it slides (walking on the spot) or takes a step.
        if let h0, let h1, abs(h1 - h0) <= 5, s.cycle || abs(p.x - q.x) < 5.2 { return 0 }
        return 1 - max(h0 == nil ? 0 : 1 - ramp(t, 0, 0.45), h1 == nil ? 0 : ramp(t, 0.55, 1))
    }

    /// The way of a foot that comes and goes: as drawn, but on what it stands on, and over any edge on the way.
    private mutating func wander(_ k: Int) {
        func sample(_ key: Int) -> Int { s.cycle ? (key * m / n) % m : key * (m - 1) / max(1, n - 1) }
        var raw = (0..<m).map { hip[$0] + reachOfLeg(k, $0) }
        let on = (0..<n).map { surface(j[$0].foot[k])?.1 }
        let fix = (0..<n).map { i -> P in
            guard let h = on[i] else { return P() }
            let q = sample(i)
            return P(0, h + Self.ankle(at(q, Self.heel, k)).y - raw[q].y)
        }
        var air = [Float](repeating: 0, count: m), ground = air, turn = air, last: Float?
        let drawnWay = raw
        for i in 0..<m {
            let (a, b, t) = between(i)
            let from = drawnWay[sample(a)] + fix[a], to = drawnWay[sample(b)] + fix[b], h0 = on[a] ?? 0, h1 = on[b] ?? 0, both = on[a] != nil && on[b] != nil
            var p = raw[i] + fix[a] + (fix[b] - fix[a]) * ramp(t, 0, 1)
            if both && abs(h1 - h0) > 5 {
                // Up onto something: first high enough, then forward over it. Down: the other way round.
                let up = h1 > h0
                p.x = mix(from.x, to.x, up ? ramp(t, 0.34, 1) : ramp(t, 0, 0.66)); p.y = mix(from.y, to.y, up ? ramp(t, 0, 0.6) : ramp(t, 0.4, 1)) + 7 * sin(.pi * t)
            } else if both && airborne(k, sample(a) + (sample(b) - sample(a)) / 2) > 0 { p.y += 9 * sin(.pi * t) }
            air[i] = airborne(k, i); ground[i] = t < 0.5 ? h0 : h1; raw[i] = p
        }
        for i in 0..<m {
            // With this foot on the ground the hips can't be further away than the leg is long.
            let v = raw[i] - hip[i], l = Self.long(v), over = max(0, l - Self.leg * 0.997)
            if over > 0 {
                let u = v / l
                hip[i] += u * over * (1 - air[i]); top[i] += u * over * (1 - air[i]); raw[i] -= u * over * air[i]
            }
            // Off the ground the foot hangs from the shin.
            let kn = joints(k, i, end: raw[i]).knee, shin = deg(atan2(raw[i].x - kn.x, kn.y - raw[i].y))
            let drawn = last ?? (at(i, Self.flex, k) - lean(i) - at(i, Self.knee, k))
            let angle = shin + 360 * ((drawn - shin) / 360).rounded()
            last = angle; turn[i] = air[i] * max(-24, 16 - angle)
        }
        for _ in 0..<4 {
            let old = turn
            for i in 0..<m {
                let p = s.cycle ? old[(i + m - 1) % m] : old[max(0, i - 1)], q = s.cycle ? old[(i + 1) % m] : old[min(m - 1, i + 1)]
                turn[i] = (p + old[i] * 2 + q) / 4
            }
        }
        steps[k] = (0..<m).map { i in
            let heel = at(i, Self.heel, k) * (1 - air[i]), a = rad(min(90, max(-60, turn[i])))
            // The toes roll off the ground, never through it.
            let low = ground[i] + (heel > 1 ? Self.ankle(heel).y * cos(a) : 9.55 * cos(a)) + max(21 * sin(a), -6.5 * sin(a)) + 0.1
            return Step(ankle: P(raw[i].x, max(raw[i].y, low)), tip: turn[i], heel: heel)
        }
    }

    /// Standing freely, the body's weight stays over the feet.
    private mutating func balance(_ standing: [Int], free: Bool) {
        let planted = standing.filter { feet[$0] == .planted }
        guard !planted.isEmpty, planted.count == standing.count, free, rest == .none, !bridge else { return }
        for i in 0..<m {
            var back = planted.map { spot[$0].x }.min() ?? 0, front = planted.map { spot[$0].x }.max() ?? 0
            // A foot that comes and goes helps while it's down.
            for k in 0..<2 where feet[k] == .stepping {
                let x = hip[i].x + reachOfLeg(k, i).x, w = 1 - airborne(k, i)
                back = min(back, mix(back, x, w)); front = max(front, mix(front, x, w))
            }
            let trunk = hip[i].x + (top[i].x - hip[i].x) * 0.62
            let arm = top[i].x + (reachOfArm(0, i).x + reachOfArm(1, i).x) * 0.5 * 30
            let leg = (hip[i].x + (back + front) / 2) / 2
            let weight = trunk * 0.58 + arm * 0.10 + leg * 0.32
            let want = min(max(weight, back + 2), front + 8)
            let shift = max(-16, min(16, (want - weight) / 0.84))
            hip[i].x += shift; top[i].x += shift
            for k in planted { pull(i, k) }
        }
    }

    // MARK: Keeping things clear of the body

    /// A thick line; the hands' bar stays outside.
    private struct Round { var a: P, b: P, ra: Float, rb: Float, front: Bool }

    /// The knee and ankle at a moment.
    private func joints(_ k: Int, _ i: Int, end there: P? = nil) -> (knee: P, ankle: P) {
        switch feet[k] {
        case .kneeling: return (spot[k], spot[k] + P(-Self.shin, 9))
        case .free:
            let q = at(i, Self.flex, k) - lean(i), kn = hip[i] + Self.down(q) * Self.thigh
            return (kn, kn + Self.down(q - at(i, Self.knee, k)) * Self.shin)
        default:
            let end = there ?? (feet[k] == .planted ? spot[k] + Self.ankle(at(i, Self.heel, k)) : (steps[k].isEmpty ? hip[i] + reachOfLeg(k, i) : steps[k][i].ankle))
            let v = end - hip[i], l = min(Self.leg, max(8, Self.long(v))), u = v / max(0.1, Self.long(v))
            let along = (Self.thigh * Self.thigh - Self.shin * Self.shin + l * l) / (2 * l), out = max(0, Self.thigh * Self.thigh - along * along).squareRoot()
            return (hip[i] + u * along + P(-u.y, u.x) * out, end)
        }
    }

    private func around(_ i: Int, legs: Bool) -> [Round] {
        let d = (top[i] - hip[i]) / Self.trunk, o = P(d.y, -d.x), h = hip[i], head = top[i] + d * 24.5 + o * 4
        var r = [Round(a: h + d * 3 + o * 2.4, b: h + d * 40 + o * 3, ra: 12.2, rb: 12.9, front: true), Round(a: head, b: head, ra: 12.6, rb: 12.6, front: false)]
        guard legs else { return r }
        for k in 0..<2 {
            let (kn, an) = joints(k, i), v = (kn - h) / Self.thigh, w = (an - kn) / max(1, Self.long(an - kn))
            r.append(Round(a: h + P(-v.y, v.x) * 2.6 + v * 3, b: kn, ra: 10.6, rb: 6.4, front: true))
            r.append(Round(a: kn, b: an, ra: 6, rb: 3.8, front: true))
            _ = w
        }
        return r
    }

    /// Moves a point out of the shapes it is in, starting gently just before it touches.
    private func outside(_ p: P, _ shapes: [Round], _ need: Float, soft: Float, behind: Bool) -> P {
        var p = p
        for _ in 0..<3 {
            for r in shapes {
                let ab = r.b - r.a, l2 = Self.dot(ab, ab), t0 = l2 > 0.01 ? Self.dot(p - r.a, ab) / l2 : 0, t = max(0, min(1, t0))
                let c = r.a + ab * t, size = mix(r.ra, r.rb, t) + need
                var v = p - c, away = Self.long(v)
                // In front of the trunk and the legs, never through to the other side.
                if r.front && !behind && l2 > 0.01 && t0 > 0 && t0 < 1 {
                    let u = ab / l2.squareRoot(), n = P(-u.y, u.x) * (r.ra > 11 ? -1 : 1)
                    v = n; away = Self.dot(p - c, n)
                    // Far on the other side is somewhere else altogether.
                    if away < -1.7 * size { continue }
                } else if away > 0.3 { v /= away } else { v = P(1, 0) }
                let deep = size - away
                guard deep > -soft else { continue }
                p += v * (deep >= soft ? deep : (deep + soft) * (deep + soft) / (4 * max(0.01, soft)))
            }
        }
        return p
    }

    private func blurred(_ q: [P]) -> [P] {
        func at(_ i: Int) -> P { s.cycle ? q[(i + m) % m] : q[i < 0 ? -i : (i >= m ? 2 * m - 2 - i : i)] }
        return (0..<m).map { (at($0 - 1) + at($0) * 2 + at($0 + 1)) / 4 }
    }

    /// The way of both hands on one bar: where the arms' angles put them, clear of the body and without corners.
    private func grips(wide: Float, thick: Float, fore: Float = SketchBody.fore, legs: Bool) -> [P] {
        let out = wide - 20.8, whole = 27.9 + fore, most = (whole * whole - out * out).squareRoot() * 0.995
        var behind = false
        var q: [P] = (0..<m).map { i in
            let r = at(i, Self.raise), w = r + at(i, Self.elbow), l0 = Self.down(r) * Self.upper + Self.down(w) * fore
            let l = max(1, Self.long(l0)), h = l0 * (max(1, l * l - out * out).squareRoot() / l)
            if h.x < -15 { behind = true }
            let d = (top[i] - hip[i]) / Self.trunk
            return top[i] + girdle(0, i) + P(d.y, -d.x) * h.x + d * h.y
        }
        let shapes = (0..<m).map { around($0, legs: legs) }
        for turn in 0..<8 {
            let end = turn == 7
            for i in 0..<m {
                q[i] = outside(q[i], shapes[i], thick + (end ? 0 : 0.8), soft: end ? 0 : 2.5, behind: behind)
                let root = top[i] + girdle(0, i), v = q[i] - root, l = Self.long(v)
                if l > most { q[i] = root + v * (most / l) }
            }
            if !end { q = blurred(q) }
        }
        return q
    }

    // MARK: The movement

    func move() -> FigMove {
        let gear = s.frames[0].gear, count = Float(m), last = Float(m - 1), round = s.cycle, all = 0..<m
        let same = all.allSatisfy { abs(at($0, Self.raise) - at($0, Self.raise, 1)) < 14 && abs(at($0, Self.elbow) - at($0, Self.elbow, 1)) < 14 }
        let raises = all.flatMap { [at($0, Self.raise), at($0, Self.raise, 1)] }, bends = all.map { at($0, Self.elbow) }
        let high = raises.max() ?? 0, low = raises.min() ?? 0, most = bends.max() ?? 0, folds = most - (bends.min() ?? 0)
        // The way from the shoulder to the hand: 0 down along the trunk, 90 ahead, 180 overhead.
        let aims = all.map { i -> Float in let r = at(i, Self.raise), v = Self.down(r) * 27.9 + Self.down(r + at(i, Self.elbow)) * 36.1; return deg(atan2(v.x, -v.y)) }
        // With raised upper arms, a hand behind the shoulder got there over the top.
        let aimLow = all.map { aims[$0] < (at($0, Self.raise) > 95 ? 0 : -110) ? aims[$0] + 360 : aims[$0] }.min() ?? 0
        let ownHands = same && hands[0] == .free && hands[1] == .free
        var way = Way()
        way.gear = gear
        // A curl turns the palms up; a press or a pull keeps them down.
        way.curls = folds > 55 && raises.allSatisfy { abs($0) < 58 } && high - low < 34 && most > 105 && (s.cable?.y ?? 50) > 0
        way.fold = (bends.min() ?? 0, most)
        way.press = gear == .dumbbells && folds > 45 && aimLow > 55
        way.mine = s.landmine != nil && gear == .none && ownHands
        way.together = ownHands && ([.barbell, .handle, .kettle, .wheel].contains(gear) || way.mine)
        if gear == .kettle && ownHands {
            // Held against the chest, or upright on both palms overhead.
            let near = all.map { i -> P in let r = at(i, Self.raise), v = Self.down(r) * 27.9 + Self.down(r + at(i, Self.elbow)) * 36.1; return v }
            if near.allSatisfy({ $0.x > 6 && $0.x < 40 && $0.y > -30 && $0.y < 12 }) { way.goblet = true; way.together = false }
            if aimLow > 72 && high > 100 { way.upright = true }
        }
        if let c = s.cable, c.x < j[0].hip.x - 10, gear == .handle, rest == .none, ownHands {
            // A cable from behind: through between the legs, to one hand beside the hip, or one to each hand.
            if low < -8 && high < 60 { way.together = false; way.one = true } else if c.y > 60 && high < 60 { way.between = true } else if (c.y > 0 || low < 60) && low < 100 { way.together = false; way.twin = true }
        }
        // Ribs to hips on the knees: the hands stay beside the forehead.
        way.rope = feet[0] == .kneeling && gear == .handle && ownHands && (s.cable?.y ?? 50) < 20 && (0..<n).allSatisfy { Self.long(j[$0].hand[0] - j[$0].head) < 15.5 }
        if way.rope { way.together = false }
        let overhead = (s.cable?.y ?? 50) < 0 && high > 70 && aimLow > 50
        way.wide = gear == .barbell ? (high > 60 ? 30 : 25.5) : (gear == .kettle ? 6.3 : (way.mine ? 5.6 : (way.between ? 3.6 : (overhead ? 34 : 15))))
        way.split = abs(spot[0].x - spot[1].x) > 22 || feet.contains(.stepping)
        way.stance = way.between ? 24 : (way.split ? 9.5 : (rest == .none ? (hands.contains(.forearm) ? 8 : 14) : 17))
        if way.together {
            // How much room what they hold needs behind it.
            let thick: Float = way.upright ? 19.5 : (way.mine ? 9.5 : (way.wide < 22 ? 4.9 : 1.7))
            way.path = grips(wide: way.wide, thick: thick, fore: way.upright ? 29.7 : Self.fore, legs: !way.between)
            if way.upright {
                // Arms drawn about straight stay that way: rounding the corners of the way took a little off its ends.
                let out = way.wide - 20.8, long = ((Self.upper + 29.7) * (Self.upper + 29.7) - out * out).squareRoot() * (rest == .back ? 1.015 : 0.985)
                for i in all {
                    let root = top[i] + girdle(0, i), v = way.path[i] - root, l = max(1, Self.long(v))
                    if l < long { way.path[i] = root + v * mix(1, long / l, 1 - ramp(at(i, Self.elbow), 15, 55)) }
                }
            }
        }
        if way.between {
            // From in front of the hips down and back between the knees.
            way.path = all.map { i in let v = max(0, min(1, self.lean(i) / 68)), a = FigMoves.mix3(Vec(0, -11.2, 21.5), Vec(0, -24, 32), Vec(0, -44, 28), v); return hip[i] + P(a.z, a.y) }
        }
        if way.mine { anchor(&way) }
        let me = self, poses = (0..<m).map { me.pose($0, way) }
        for case .wall(let x) in s.props where !hands.contains(.wall) { way.wall = wall(x, poses) }

        // How far the joint that turns the most goes.
        var sweep = folds + (way.curls ? 60 : 0)
        var pace: Float = 0
        for what in [Self.lean, Self.raise, Self.raise + 1, Self.elbow, Self.elbow + 1, Self.flex, Self.flex + 1, Self.knee, Self.knee + 1] {
            let v = all.map { f[$0][what] }
            if what != Self.elbow { sweep = max(sweep, (v.max() ?? 0) - (v.min() ?? 0)) }
            for i in 1..<max(2, m) where i < m { pace = max(pace, abs(v[i] - v[i - 1]) * last) }
        }
        // Turning a hand over on its way to the other shoulder takes a moment, too.
        if hands.contains(.tap) { sweep = max(sweep, meanLean > 125 ? 275 : 230) }
        var move = s.timed(sweep: sweep, pace: pace) { u in Self.through(poses, round ? u * count : u * last, round) }
        if (1..<n).allSatisfy({ i in FigSketch.apart(keys()[i], keys()[0]) < 1.8 }) { move = .hold(poses[0], seconds: 3.6) }
        move.gear = { g in me.equip(g, way, same: same) }
        let lean = meanLean
        // From behind, when a wall in front would hide the body.
        if hands.contains(.wall) || (way.wall ?? -1000) > hip[0].x { return move.seen(-122, swing: 16, pitch: 8) }
        if lean > 105 && feet.contains(.planted) { return move.seen(-88, swing: 14, pitch: 9) }
        if rest == .back || rest == .slope || bridge || lean < -45 { return move.seen(-56, swing: 18, pitch: 12) }
        if lean > 50 && gear != .barbell || rest == .front || rest == .prone { return move.seen(-62, swing: 18, pitch: 11) }
        return move.seen(s.cable != nil || hands[0] == .bar ? -58 : -48, swing: 20)
    }

    /// How the arms are used, all through the movement.
    private struct Way {
        var gear = FigSketch.Gear.none
        /// What the hands do: curl, press, stay on one bar, work alone, hold a cable from between the legs or one each.
        var curls = false, press = false, together = false, one = false, between = false, twin = false, mine = false
        /// How a weight in both hands is held, and a rope beside the forehead.
        var goblet = false, upright = false, rope = false
        var split = false
        var fold: (Float, Float) = (0, 0)
        var wide: Float = 14, stance: Float = 14
        var path: [P] = []
        /// The other end of a bar that turns on the floor.
        var anchor = P(), long: Float = 0
        /// Where a wall stands.
        var wall: Float?
    }

    /// Right where the body leans on it, when it's drawn close to the body.
    private func wall(_ x: Float, _ poses: [FigPose]) -> Float {
        let side: Float = x < j[0].hip.x ? -1 : 1, drawn = side * (hip[0].x + (x - j[0].hip.x) * 2.3)
        guard let body = FigureBody.current else { return side * drawn }
        var far = -Float.infinity
        for p in poses {
            let st = body.solve(p)
            for o in body.outline { far = max(far, side * st.place(o.at, on: o.bone, body).z) }
        }
        // An elbow that swings past needs a little air.
        let air: Float = hands.contains(.tap) ? 5 : 2.4
        return side * (drawn < far + 24 ? far + air : drawn)
    }

    /// The end of a landmine's bar goes around its other end on the floor.
    private func anchor(_ way: inout Way) {
        let front = meanLean < 40, from = front ? (hip.map(\.x).max() ?? 0) : (hip.map(\.x).min() ?? 0)
        var best = Float.infinity
        for k in 0...24 {
            let a = P(from + (front ? 1 : -1) * (70 + Float(k) * 5), 6), far = way.path.map { Self.long($0 - a) }
            let l = far.reduce(0, +) / Float(m), off = far.map { abs($0 - l) }.max() ?? 0, cost = off + 0.03 * abs(l - 195)
            if cost < best && l < 215 && l > 90 { best = cost; way.anchor = a; way.long = l }
        }
        guard best < .infinity else { return }
        let a = way.anchor, l = way.long
        way.path = way.path.map { a + ($0 - a) * (l / Self.long($0 - a)) }
    }

    /// A smooth way through poses at even moments.
    private static func through(_ p: [FigPose], _ x: Float, _ round: Bool) -> FigPose {
        let n = p.count, i = round ? Int(x.rounded(.down)) : min(n - 2, max(0, Int(x))), t = x - Float(i), t2 = t * t, t3 = t2 * t
        func at(_ k: Int) -> FigPose { round ? p[((k % n) + n) % n] : p[min(n - 1, max(0, k))] }
        let a = at(i - 1) * (-0.5 * t3 + t2 - 0.5 * t), b = at(i) * (1.5 * t3 - 2.5 * t2 + 1)
        let c = at(i + 1) * (-1.5 * t3 + 2 * t2 + 0.5 * t), d = at(i + 2) * (0.5 * t3 - 0.5 * t2)
        var out = b + a
        out = out + c
        out = out + d
        // A smooth way swings a little past its ends. Hands and feet don't: that would be into the floor.
        let from = at(i), to = at(i + 1)
        out.armL.at.y = max(out.armL.at.y, min(from.armL.at.y, to.armL.at.y)); out.armR.at.y = max(out.armR.at.y, min(from.armR.at.y, to.armR.at.y))
        out.legL.at.y = max(out.legL.at.y, min(from.legL.at.y, to.legL.at.y)); out.legR.at.y = max(out.legR.at.y, min(from.legR.at.y, to.legR.at.y))
        return out
    }

    private func pose(_ i: Int, _ way: Way) -> FigPose {
        var p = FigPose()
        let d = top[i] - hip[i]
        var lean = deg(atan2(d.x, d.y))
        // Upside down and beyond stays continuous.
        lean += 360 * ((self.lean(i) - lean) / 360).rounded()
        if plank { lean -= 3.2 }
        p.hips = Vec(0, hip[i].y, hip[i].x); p.lean = lean - curl[i]; p.bend = curl[i]
        if bridge && bridgeTop == 0 {
            // The hips come up off the floor, the ribs stay on it.
            let c = min(44, max(0, -90 - lean) * 2)
            p.lean = lean - c / 2; p.bend = c
        }
        if way.between { p.hips.y -= 1 }
        // The eyes stay ahead when the body tips forward.
        switch rest {
        case .back, .slope: p.chin = mix(-8, 8, ramp(curl[i], 0, 30))
        case .recline: p.chin = 8
        case .front: p.chin = -20; p.bend = restTop > 20 ? -9 : -4
        case .prone: p.chin = -14; p.bend = -2
        default: p.chin = lean < -60 ? -6 : -min(24, max(0, lean - 12) * 0.32)
        }
        if lean > 130 { p.chin = -20 }
        var give: Float = 0
        if rest == .none {
            // Hips fold and stretch only so far. Past that the lower back gives.
            var round: Float = 0, arch: Float = 0
            for k in 0..<2 {
                let thigh = joints(k, i).knee - hip[i]
                var fold = FigSketch.wrap(deg(atan2(thigh.x, -thigh.y)) + p.lean)
                if fold < -110 { fold += 360 }
                round = max(round, min(26, fold - 133)); arch = max(arch, min(12, -26 - fold))
            }
            give = arch - round
            let before = FigMoves.spine(p.lean, p.bend)
            p.lean += give; p.bend -= give * 1.9
            // Hands that hold on keep the shoulders where they are.
            if hands.contains(where: { ![.free, .head].contains($0) }) { p.hips += before - FigMoves.spine(p.lean, p.bend) }
        }
        let up = FigMoves.spine(p.lean, p.bend), shoulder = P(up.z, up.y) + P(p.hips.z, p.hips.y)
        for k in 0..<2 {
            var a = arm(k, i, shoulder, lean, way)
            if way.gear == .none && hands[k] == .free && !way.mine { a.fist = 0.35 }
            var l = leg(k, i, way)
            if l.mode == .angles { l.hip += give }
            if k == 0 { p.armR = a; p.legR = l } else { p.armL = a; p.legL = l }
        }
        if hands.contains(.tap) {
            // The weight moves over the hand that stays.
            let up = [0, 1].map { hands[$0] == .tap ? tapped($0, i) : 0 }, over = up[0] - up[1]
            p.hips.x = (lean > 125 ? 6 : 3.5) * over; if lean > 125 { p.tilt = -2.5 * over }
        }
        if hands[0] == .head { FigMoves.handsByHead(&p) }
        if way.goblet { p.arms.mode = .grip; p.arms.space = .chest; p.arms.at = Vec(6.4, 6, 30); p.arms.axis = Vec(0, 1, 0.12); p.arms.toward = Vec(0.5, -1, 0); p.arms.wrist = 6; p.arms.fist = 1 }
        if way.rope { p.arms.mode = .grip; p.arms.space = .head; p.arms.at = Vec(7.6, 22, 13.5); p.arms.axis = Vec(-0.2, 0.6, 1); p.arms.toward = Vec(0.8, -1, 0.3); p.arms.wrist = 2; p.arms.fist = 1; p.chin = curl[i] * 0.25 }
        if way.gear == .backBar { FigMoves.barOnBack(&p) }
        if way.gear == .hipBar {
            // The bar sits in the crease of the hips, a little further up the belly the more they fold.
            let open = 1 - ramp(at(i, Self.flex), 20, 75)
            p.arms.mode = .grip; p.arms.space = .pelvis; p.arms.at = FigMoves.mix3(Vec(31, 9.8, 22.8), Vec(31, 7.4, 22.4), Vec(31, 4.3, 19.4), open); p.arms.axis = Vec(-1, 0, 0); p.arms.toward = Vec(1, 0, -0.8); p.arms.wrist = 4; p.arms.fist = 1
        }
        return p
    }

    /// The way an elbow points (in the chest's directions) when the arm reaches `r` degrees forward from hanging.
    private static func elbows(_ r: Float, out: Float) -> Vec { Vec(out, -sin(rad(r)), -cos(rad(r))) }

    private func arm(_ k: Int, _ i: Int, _ shoulder: P, _ lean: Float, _ way: Way) -> FigArm {
        var a = FigArm()
        var r = at(i, Self.raise, k)
        let e = at(i, Self.elbow, k)
        let along = Self.way(lean), forward = P(along.y, -along.x)
        /// The direction from the shoulder to a point: 0 down along the trunk, 90 ahead.
        func toward(_ p: P) -> Float { let d = p - shoulder; return deg(atan2(Self.dot(d, forward), -Self.dot(d, along))) }
        switch hands[k] {
        case .bar, .held:
            a.mode = .grip; a.axis = Vec(-1, 0, 0); a.wrist = 4
            a.at = Vec(hands[k] == .bar ? 29 : 24, palm[k].y, palm[k].x); a.toward = Self.elbows(toward(palm[k]), out: 0.7)
            return a
        case .dip:
            a.mode = .grip; a.axis = Vec(0, 0, 1); a.wrist = 14
            a.at = Vec(27, palm[k].y, palm[k].x); a.toward = Self.elbows(toward(palm[k]), out: 0.35)
            return a
        case .chair:
            a.mode = .grip; a.at = Vec(26, palm[k].y, palm[k].x); a.axis = Vec(0, 1, 0.1); a.toward = Vec(0.4, -1, -0.5); a.wrist = 4; a.shrug = 5
            return a
        case .flat where (rest == .back || bridge) && (palmTop[k] ?? 0) == 0:
            // Beside the hips, palms on the floor.
            a.mode = .flat; a.fist = 0; a.at = Vec(31, 0.9, palm[k].x); a.axis = Vec(0.1, 0, 1); a.palm = Vec(0, -1, 0); a.toward = Vec(1, 0.1, 1)
            return a
        case .flat, .wall:
            a.mode = .flat; a.fist = 0; a.wrist = 0
            a.axis = hands[k] == .wall ? Vec(0.1, 1, 0) : Vec(0.12, 0, 1); a.palm = hands[k] == .wall ? Vec(0, 0, 1) : Vec(0, -1, 0)
            a.at = Vec(24, palm[k].y, palm[k].x); a.toward = Self.elbows(toward(palm[k]), out: 0.7)
            if pushes(k) {
                // A little wider than the shoulders, elbows back: the forearms stay close to upright.
                a.at.x = palm[k].y > 0 ? 28 : 29; a.toward = palm[k].y > 0 ? Vec(0.5, -0.6, -0.9) : Vec(0.35, -0.3, -1)
            } else if hands[k] == .flat, palm[k].y > 0, lean < 40, toward(palm[k]) < 0 {
                // On a bench behind the back: the palms rest on the edge, the fingers hang over it.
                a.at.x = 23; a.axis = Vec(0.12, -0.3, 1); a.palm = Vec(0, -1, -0.3); a.fist = 0.3; a.toward = Vec(0.25, 0, -1)
            }
            return a
        case .forearm:
            a.mode = .grip; a.at = Vec(14, 5.6, palm[k].x); a.axis = Vec(-0.2, 1, 0); a.toward = Vec(0.3, -1.1, 0.9); a.wrist = 2
            return a
        case .tap:
            // The palm leaves the floor, turns over and touches the other shoulder.
            let t = tapped(k, i), z = palm[k].x
            a.mode = .flat
            if lean > 125 {
                // Upside down the hand hangs loose on the way and lands flat on the other shoulder.
                a.at = FigMoves.mix3(Vec(21, 0, z), Vec(14, 30, z - 17), Vec(-15, 52, z - 9), t); a.fist = 0.3 * sin(.pi * t)
                a.palm = FigMoves.mix3(Vec(0, -1, 0), Vec(-1, 0, 0), Vec(0, 0, 1), t); a.axis = FigMoves.mix3(Vec(0.12, 0, 1), Vec(-0.2, -1, 0), Vec(-1, 0.1, 0.1), t)
                a.toward = mix(Vec(1, 0, 0.4), Vec(1, -0.7, 0.8), t)
            } else {
                a.at = FigMoves.mix3(Vec(22, 0, z), Vec(9, 25, z + 3), Vec(-11.5, 44, z - 1), t); a.fist = 0.12 * t
                a.palm = Vec(-sin(.pi * t), -cos(.pi * t), 0); a.axis = mix(Vec(0.12, 0, 1), Vec(-1, 0.1, 0.35), t); a.toward = mix(Vec(0.75, -0.9, -0.6), Vec(1, -0.7, 0.8), t)
            }
            return a
        case .free, .head: break
        }
        if way.together {
            let hand = way.path[i]
            a.mode = .grip; a.at = Vec(way.wide, hand.y, hand.x); a.wrist = 5
            a.axis = Vec(way.curls ? 1 : -1, 0, 0); a.toward = Self.elbows(toward(hand), out: way.curls || way.wide < 22 ? 0.4 : 0.75)
            if way.gear == .wheel { a.at = Vec(11, 9, hand.x); a.toward = Vec(0.6, 0, -1) }
            if way.upright {
                // One end of the weight lies on both palms, the rest hangs between the wrists.
                a.mode = .flat; a.fist = 0.22; a.wrist = 0; a.toward = Vec(0.5, 0.3, 1)
                let tilt = rad(mix(-12, 26, ramp(shoulder.x - hand.x, 0, 45)))
                a.palm = Vec(0, cos(tilt), -sin(tilt)); a.axis = Vec(-0.16, -sin(tilt), -cos(tilt))
            }
            if way.between { a.axis = Vec(-0.1, 0.4, 0.9); a.toward = Vec(1, 0, -0.6) }
            if way.mine {
                // One hand above the other around the thick end of the bar.
                let d = Vec(0, hand.y - way.anchor.y, hand.x - way.anchor.x).unit
                a.axis = d; a.at = Vec(0, hand.y, hand.x) + d * (k == 1 ? 5.3 : -5.3); a.wrist = 6; a.thick = 0.95; a.toward = Self.elbows(toward(hand), out: 0.75)
            }
            return a
        }
        if way.one && k == 1 { FigMoves.handOnHip(&a); return a }
        if way.curls && r < -14 && !way.one {
            // Elbows behind the body: the hands come up beside it, not through it.
            let u = max(0, min(1, (e - way.fold.0) / max(1, way.fold.1 - way.fold.0))), top = min(e, 136), w = r - lean + top
            let el = shoulder + Self.down(r - lean) * 28.5, x = 26 + 9.5 * sin(.pi * min(1, u * 0.8))
            a.mode = .grip; a.at = FigMoves.arc(Vec(x, el.y, el.x), 35, w); a.axis = Vec(1, 0, 0) + FigMoves.palmUp(w) * 0.12
            a.toward = Self.elbows(toward(P(a.at.z, a.at.y)), out: 0.25); a.wrist = mix(4, -4, u)
            return a
        }
        // Beside the seat or the bench, not through it.
        if way.gear == .none && (rest == .back || rest == .recline || rest == .slope) { r = max(r, restTop > 20 ? 8 : 4) }
        // Each hand by itself: a little out from the side, and farther out in a press or a pull.
        let near = 1 - ramp(abs(r), 25, 60), least: Float = (way.twin ? 0.3 : 0.17) + 0.05 * near * (1 - ramp(e, 10, 60)) * (1 - ramp(abs(r), 6, 18))
        let out = least + 0.5 * ramp(abs(r), 25, 75) * ramp(e, 25, 90) + 0.16 * ramp(-r, 5, 35) * ramp(e, 40, 90)
        let d = Vec(out, -cos(rad(r)), sin(rad(r))).unit
        a.raise = deg(acos(max(-1, min(1, -d.y)))); a.plane = deg(atan2(d.x, d.z)); a.elbow = way.curls ? min(e, 134) : e
        a.toward = Vec(0, sin(rad(r)), cos(rad(r)))
        // The palm turns up on the way in a curl, and faces the feet in a press.
        a.turn = way.curls ? 84 * ramp(e, 18, 72) : (way.press ? -72 : 0)
        a.wrist = way.curls ? 2 : 5
        return a
    }

    /// How far a hand is on its way from the floor to the other shoulder.
    private func tapped(_ k: Int, _ i: Int) -> Float { max(0, min(1, (88.5 - at(i, Self.handY, k)) / 18)) }

    private func leg(_ k: Int, _ i: Int, _ way: Way) -> FigLeg {
        var l = FigLeg()
        let heels = (0..<m).map { at($0, Self.heel, k) }, most = heels.max() ?? 0, h = heels[i]
        switch feet[k] {
        case .planted:
            // How the foot is turned stays the same all through.
            l.at = Vec(way.stance, spotTop[k] ?? 0, spot[k].x); l.heel = h; l.toeOut = most > 20 ? 2 : 10; l.knee = Vec(0.12, most > 45 ? -0.6 : 0, 0)
            if plank { l.heel = i < tips.count ? tips[i] : 75; l.toeOut = 0; l.knee = Vec(0, -1, 0) }
            if rest == .back || bridge { l.knee = Vec(0.12, 0.7, 0) }
            if rest == .slope { l.at = Vec(9, 36, 46); l.tip = 16; l.heel = 0; l.toeOut = 4; l.knee = Vec(0.1, 1, 0) }
        case .kneeling:
            FigMoves.kneel(&l, x: way.stance > 12 && (spotTop[k] ?? 0) == 0 ? 9.5 : 13, z: spot[k].x - 44.2)
            l.at.y += spotTop[k] ?? 0
        case .stepping:
            let step = steps[k][i], (kn, ankle) = joints(k, i), a = rad(step.tip), from = Self.ankle(step.heel)
            l.tip = step.tip; l.heel = step.heel; l.toeOut = 5
            // The knee bends the way the leg is drawn, wherever the foot points.
            let v = kn - (hip[i] + ankle) / 2, w = v / max(1, Self.long(v))
            l.knee = Vec(0.1, w.y * 3, w.x * 3)
            // The spot under the ankle, turned with the foot.
            l.at = Vec(way.stance, ankle.y - from.y * cos(a) + from.x * sin(a), ankle.x - from.x * cos(a) - from.y * sin(a))
        case .free:
            // Not through the floor.
            var hipAngle = at(i, Self.flex, k)
            let bend = at(i, Self.knee, k), tilt = lean(i), face = rest == .front, room: (Float, Float) = face ? (11.5, 8) : (10, 11)
            if rest != .none && restTop < 20 {
                for _ in 0..<80 {
                    let q = hipAngle - tilt, kn = hip[i] + Self.down(q) * Self.thigh, an = kn + Self.down(q - bend) * Self.shin
                    guard kn.y < room.0 || an.y < room.1 else { break }
                    hipAngle += face ? -0.5 : 0.5
                }
            }
            l.mode = .angles; l.hip = hipAngle; l.bend = bend; l.out = 3; l.turn = 3
            l.point = rest == .seat ? 4 : (face ? mix(80, 14, ramp(bend, 10, 60)) : 24)
        }
        return l
    }

    // MARK: Equipment

    private func equip(_ g: FigGear, _ way: Way, same: Bool) {
        switch way.gear {
        case .barbell: g.barbell()
        case .dumbbells: g.dumbbells()
        case .dumbbell: g.dumbbells([1])
        case .backBar: FigMoves.backBar(g)
        case .hipBar:
            g.barbell()
            g.moving(FigGear.bar) { g.with(.pad) { g.rod(Vec(-19, 0, 0), Vec(19, 0, 0), 3.3, sides: 22) } }
        case .kettle where way.goblet:
            g.kettlebell { st in
                let up = (st.gripAxis[0] + st.gripAxis[1]).unit
                return .along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2 + up * 3.4, up: up)
            }
        case .kettle where way.upright:
            g.uprightDumbbell { st in
                let up = (st.gripPalm[0] + st.gripPalm[1]).unit
                return .along(up, at: (st.rest[0] + st.rest[1]) / 2 - up * 6.9, up: Vec(1, 0, 0))
            }
        case .kettle:
            g.kettlebell { st in
                // Below the hands, or swung out in line with straight arms.
                let hand = same ? (st.grip[0] + st.grip[1]) / 2 : st.grip[1], elbow = st.joint[Bone.side(1) + Bone.foreArm1]
                let swing = 1 - ramp(st.flex[1], 35, 80)
                let up = mix(Vec(0, 1, 0), (elbow * Vec(0, 1, 1) - hand * Vec(0, 1, 1)).unit, swing).unit
                return .along(same ? st.grip[0] - st.grip[1] : st.gripAxis[1], at: hand, up: up)
            }
        case .wheel:
            g.moving(FigGear.bar) {
                g.with(.chrome) { g.rod(Vec(-17.5, 0, 0), Vec(17.5, 0, 0), 1.3) }
                g.with(.rubber) { g.rod(Vec(-3.2, 0, 0), Vec(3.2, 0, 0), 9, sides: 44) }
                g.with(.hub) { g.rod(Vec(-3.7, 0, 0), Vec(3.7, 0, 0), 4, sides: 28) }
            }
        case .handle: if way.together && !way.between { g.shortBar(half: way.wide + 9) } else if !way.between && !way.rope { g.handle(1); if !way.one && same { g.handle(0) } }
        case .none: break
        }
        support(g, way)
        if let c = s.cable { pulley(g, c, way) }
        if way.mine && way.long > 0 {
            // The bar turns on the floor in front, or behind someone bent over it.
            let anchor = Vec(0, way.anchor.y, way.anchor.x), l = way.long
            g.moving({ st in let c = (st.grip[0] + st.grip[1]) / 2; return .along(c - anchor, at: c) }) {
                g.with(.chrome) { g.rod(Vec(-21, 0, 0), Vec(11, 0, 0), 2.4, sides: 20); g.rod(Vec(-l, 0, 0), Vec(-21, 0, 0), 1.4, sides: 16) }
                g.with(.hub) { g.rod(Vec(-23, 0, 0), Vec(-21, 0, 0), 3.6, sides: 22) }
                g.plate(Vec(-16, 0, 0), along: Vec(1, 0, 0), 15, 4)
            }
            g.post(anchor - Vec(0, 3.5, -2), Vec(34, 5, 34)); g.with(.hub) { g.rod(anchor - Vec(5, 0, 0), anchor + Vec(5, 0, 0), 4) }
        }
    }

    private func support(_ g: FigGear, _ way: Way) {
        let h = Vec(0, hip[0].y, hip[0].x), lean = meanLean
        let ends = hip + top + spot.enumerated().filter { feet[$0.offset] != .free }.map(\.element), low = (ends.map(\.x).min() ?? -60) - 34, far = (ends.map(\.x).max() ?? 60) + 34
        switch rest {
        case .back where restTop > 20: g.flatBench(top: restTop - 8.6, from: h.z - 82, to: h.z + 13)
        case .front where restTop > 20: g.flatBench(top: restTop - 14, from: h.z - 30, to: h.z + 57)
        case .recline:
            let a = min(-14, lean), u = FigMoves.trunk(Vec(), a, up: 1, out: 0), o = FigMoves.trunk(Vec(), a, up: 0, out: 1)
            g.inclineBench(angle: 90 + a, hinge: h - u * 8 - o * 8.3, back: 80, seat: 36, seatTilt: 6)
        case .seat where restTop > 20:
            // A seat on one post, with a back rest when something is drawn behind the back.
            var back = false
            for case .pad(let a, let b) in s.props where gap((j[0].hip + j[0].shoulder) / 2, a, b) < 14 && (a.x + b.x) / 2 < j[0].hip.x { back = true }
            if back && abs(lean) < 14 { FigMoves.seat(g, hips: h, lean: min(0, lean)) } else {
                g.plainPad(h + Vec(0, -13.2, 3), Vec(38, 7, 36))
                g.post(Vec(0, (h.y - 17) / 2, h.z), Vec(9, h.y - 17, 9)); g.post(Vec(0, 2.5, h.z), Vec(46, 5, 8)); g.post(Vec(0, 2.5, h.z - 8), Vec(8, 5, 44))
            }
        case .prone: FigMoves.pronePad(g, h, FigMoves.trunk(Vec(), 52, up: 1, out: 0), FigMoves.trunk(Vec(), 52, up: 0, out: 1), 52)
        case .slope: FigMoves.declineBoard(g)
        case .none: break
        default: g.floorMat(from: low, to: far)
        }
        if bridge {
            if bridgeTop > 0 { FigMoves.crossBench(g, z: blades.x - 13, top: bridgeTop, wide: 112) } else { g.floorMat(from: low, to: far) }
        }
        let floorKnees = [0, 1].contains { feet[$0] == .kneeling && (spotTop[$0] ?? 0) == 0 }
        if floorKnees || hands.contains(.forearm) { g.floorMat(from: low, to: far + (hands.contains(.forearm) ? 14 : 0)) }
        // What hands and feet are on.
        if let k = [0, 1].first(where: { hands[$0] == .bar }) {
            if palm[k].y > 170 { g.pullUpBar(y: palm[k].y, z: palm[k].x) } else {
                let y = palm[k].y, z = palm[k].x
                g.with(.chrome) { g.rod(Vec(-62, y, z), Vec(62, y, z), 1.45, sides: 20) }
                for e in [Float(-1), 1] { g.post(Vec(e * 60, y * 0.61, z), Vec(6, y * 1.22, 6)); g.post(Vec(e * 60, 2.2, z), Vec(6, 4.4, 60)) }
            }
        }
        if let k = [0, 1].first(where: { hands[$0] == .dip }) { g.dipBars(y: palm[k].y, from: palm[k].x - 26, to: palm[k].x + 26) }
        if let k = [0, 1].first(where: { hands[$0] == .chair }) { FigMoves.armStand(g, y: palm[k].y, z: palm[k].x) }
        if let k = [0, 1].first(where: { hands[$0] == .wall }) { g.wall(z: palm[k].x + 2.5) }
        for k in 0..<2 where hands[k] == .held { g.handle(1 - k) }
        let bench = [0, 1].first { feet[$0] == .kneeling && (spotTop[$0] ?? 0) > 0 }
        if let k = bench {
            // Along one side, under a knee and a hand.
            let x: Float = k == 1 ? 14 : -14, z = spot[k].x + 6
            g.plainPad(Vec(x, 40.6, z), Vec(29, 6.8, 118)); g.post(Vec(x, 34.8, z), Vec(7, 5, 100))
            for e in [z - 42, z + 42] { g.post(Vec(x, 17, e), Vec(6, 35, 6)); g.post(Vec(x + (k == 1 ? 5 : -5), 2.2, e), Vec(32, 4.4, 6)) }
        }
        if bench == nil, let k = [0, 1].first(where: { hands[$0] == .flat && (palmTop[$0] ?? 0) > 0 }), rest == .none || restTop < 20 {
            FigMoves.crossBench(g, z: palm[k].x + (lean < 25 ? -10.5 : 4), top: palmTop[k] ?? 44)
        }
        for k in 0..<2 {
            guard feet[k] == .planted, rest == .none || rest == .back, let t = spotTop[k], t > 0 else { continue }
            if k == 1, feet[0] == .planted, abs(spot[0].x - spot[1].x) < 20 { continue }
            if at(0, Self.heel, k) > 40 || t == 44 || plank { FigMoves.crossBench(g, z: spot[k].x + 13.7, top: t) } else { g.woodBox(Vec(0, t / 2, spot[k].x + 12.5), Vec(58, t, 42)) }
        }
        var boxed = (0..<2).contains { feet[$0] == .planted && (spotTop[$0] ?? 0) > 0 }
        for k in 0..<2 where feet[k] == .stepping && !boxed {
            guard let i = (0..<n).first(where: { (surface(j[$0].foot[k])?.1 ?? 0) > 0 }), let t = surface(j[i].foot[k])?.1 else { continue }
            let q = s.cycle ? i * m / n : i * (m - 1) / max(1, n - 1), x = steps[k][q].ankle.x
            g.woodBox(Vec(0, t / 2, x + 12.5), Vec(58, t, 42)); boxed = true
        }
        // A box to sit down to.
        if !boxed, rest == .none, !bridge, !feet.contains(.free) || hands[0] == .free {
            for case .box(let a, let b, _) in s.props {
                let i = (0..<m).min { hip[$0].y < hip[$1].y } ?? 0, x = at(i, Self.hipX)
                guard x > a - 8, x < b + 8, !feet.contains(where: { $0 == .stepping }), (0..<2).allSatisfy({ (spotTop[$0] ?? 0) == 0 }), hip[i].y < 75 else { continue }
                let t = hip[i].y - 9.6
                g.woodBox(Vec(0, t / 2, hip[i].x - 14), Vec(52, t, 38))
            }
        }
        if let z = way.wall { g.behind { g.wall(z: z) } }
    }

    private func pulley(_ g: FigGear, _ c: SIMD2<Float>, _ way: Way) {
        let both = way.together || !way.one && hands[0] != .free
        let hold: (FigState) -> Vec = { st in both ? (st.grip[0] + st.grip[1]) / 2 : st.grip[1] }
        let side: Float = c.x >= j[0].hip.x ? 1 : -1, y = min(204, max(15, (92 - c.y) * 2.25)), over = y > 185
        if way.twin {
            // One on each side behind, a handle for each hand.
            let z = (hip.map(\.x).min() ?? 0) - 46, high = min(178, max(15, y))
            for s in 0..<2 {
                let x: Float = s == 0 ? 1 : -1, from = Vec(x * 80, high, z)
                g.behind { g.tower(at: Vec(x * 96, 0, z - 14), height: 196, arm: from, pulled: { st in max(0, (st.grip[s] - from).length - 58) }, facing: Vec(-x * 0.7, 0, 0.7)) }
                FigMoves.strap(g, s, toward: from); g.cable(from: from, to: { st in st.grip[s] + (from - st.grip[s]).unit * 9 })
            }
            return
        }
        if way.one && side < 0 {
            // Beside the body, straight back from the hand.
            let from = Vec(-27, max(y, 26), (hip.map(\.x).min() ?? 0) - 82)
            g.behind { g.tower(at: Vec(-27, 0, from.z - 22), height: 190, arm: from, pulled: { st in max(0, (st.grip[1] - from).length - 58) }, facing: Vec(0, 0, 1)) }
            FigMoves.strap(g, 1, toward: from); g.cable(from: from, to: { st in st.grip[1] + (from - st.grip[1]).unit * 9 })
            return
        }
        // From behind at the height of the body it would run through it: put it to the side.
        if side < 0 && !over && y > 60 && !way.one {
            let z = way.path.isEmpty ? top[0].x + 20 : way.path.map(\.x).reduce(0, +) / Float(way.path.count)
            let from = Vec(92, y, z)
            g.behind { g.tower(at: Vec(116, 0, z), height: max(180, y + 20), arm: from, pulled: { st in max(0, (hold(st) - from).length - 82) }, facing: Vec(-1, 0, 0)) }
            g.cable(from: from, to: hold)
            return
        }
        // Out of the way of everything the body does.
        var most: Float = 30
        for i in 0..<m { most = max(most, side * hip[i].x + 24, side * top[i].x + 24, side * joints(0, i).ankle.x + 18) }
        if way.rope { most = max(most, (top.map(\.x).max() ?? 0) + 40) }
        let post = side * max(over ? 82 : 74, most + (over ? 40 : 30)), at = Vec(0, y, post - side * (over ? 36 : 20))
        g.behind { g.tower(at: Vec(0, 0, post), height: max(216 * (over ? 1 : 0.75), y + 14), arm: at, pulled: { st in max(0, (hold(st) - at).length - 48) }, facing: Vec(0, 0, -side)) }
        if way.between { FigMoves.ropeBetween(g, from: at) } else if way.rope { FigMoves.ropeBetween(g, from: at, 20) } else { g.cable(from: at, to: hold) }
    }
}

private extension FigSketch {
    static func apart(_ a: SIMD32<Float>, _ b: SIMD32<Float>) -> Float { let d = a - b; return (d * d).sum().squareRoot() }
}
