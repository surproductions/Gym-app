import Foundation

// Turns a stick figure's poses into a movement of the real figure. The drawing's proportions aren't a person's, so its
// joint angles are what counts: they go onto the real body, and then the whole body shifts until the feet, the hands or
// the back are where they rest.

extension FigSketch {
    /// The movement for the figure. The id must be the exercise's own.
    func move(id: String) -> FigMove? {
        let m = frames.count > 1 ? SketchBody(self).move() : (front.count > 1 ? frontMove() : nil)
        return m?.named(id)
    }

    /// The time a repetition is spread over, and the way through its poses.
    fileprivate func timed(_ path: @escaping (Float) -> FigPose) -> FigMove {
        if cycle { return .cycle(seconds: max(0.9, seconds), path) }
        let t = max(1.6, seconds)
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

    // MARK: Seen from the front

    private func frontMove() -> FigMove {
        let f = front, keys = f.map { p -> SIMD32<Float> in
            var v = SIMD32<Float>(repeating: 0)
            v[0] = p.abduct; v[1] = p.elbow; v[2] = p.side
            return v
        }
        let gear = f[0].gear, one = f[0].oneArm, last = Float(f.count - 1)
        var m = timed { u in
            let v = Self.between(keys, u * last, round: false)
            return FigMoves.stand.with { p in
                p.side = v[2]; p.legs.at = Vec(13, 0, -2.5)
                var a = FigArm()
                a.raise = max(7, v[0]); a.plane = 78; a.elbow = max(4, abs(v[1])); a.toward = Vec(cos(rad(v[0])), sin(rad(v[0])), 0.25)
                a.turn = -80 * ramp(v[0], 20, 70); a.fist = gear == .none ? 0.35 : 1; a.wrist = 4
                p.armR = a
                if one { p.armL.raise = 9; p.armL.plane = 70; p.armL.elbow = 10; p.armL.fist = 0.4 } else { p.armL = a }
            }
        }
        m.gear = { g in
            switch gear {
            case .barbell: g.barbell(plate: 15)
            case .dumbbells: if one { g.dumbbells([1]) } else { g.dumbbells() }
            case .dumbbell, .kettle: g.dumbbells([1])
            case .handle:
                // A low pulley on the other side; the cable runs in front of the body.
                let low = Vec(62, 18, 16)
                g.behind { g.tower(at: Vec(84, 0, 16), height: 150, arm: low, pulled: { st in max(0, (st.grip[1] - low).length - 60) }, facing: Vec(-1, 0, 0)) }
                g.cable(from: low) { $0.grip[1] }; g.handle(1)
                if !one { g.handle(0) }
            default: break
            }
        }
        return m.seen(-14, swing: 26)
    }
}

/// The stick figure on the real body, in its middle plane: x forward, y up, in centimetres.
private struct SketchBody {
    typealias P = SIMD2<Float>
    enum Hand { case free, bar, dip, flat, wall, held }
    enum Foot { case free, planted, stepping, kneeling }
    enum Rest { case none, back, front, seat }

    // Lengths of the real body: hips to shoulders, shoulder to elbow, elbow to a held bar, shoulder to a flat palm, hip to
    // ankle, hip to knee.
    static let trunk: Float = 45.27, upper: Float = 27.9, fore: Float = 36.1, flat: Float = 57.6, leg: Float = 86.1, thigh: Float = 42.07

    let s: FigSketch
    let n: Int
    let j: [FigSketch.Joints]
    var hands = [Hand.free, .free], feet = [Foot.free, .free]
    var rest = Rest.none, restTop: Float = 0
    /// The shoulders stay on something while the hips move (a hip thrust).
    var bridge = false, bridgeTop: Float = 0
    /// Hips and shoulders in each pose, how much of the trunk's lean is the spine rounding, the fixed spots of feet and
    /// hands.
    var hip: [P], top: [P], curl: [Float]
    var spot = [P(), P()], palm = [P(), P()]
    var spotTop: [Float?] = [nil, nil], palmTop: [Float?] = [nil, nil]
    var raise: [[Float]] = [], elbow: [[Float]] = [], flex: [[Float]] = [], knee: [[Float]] = [], heel: [[Float]] = []
    var legs: [[P]] = [], arms: [[P]] = []

    static func way(_ lean: Float) -> P { P(sin(rad(lean)), cos(rad(lean))) }
    static func long(_ v: P) -> Float { (v * v).sum().squareRoot() }
    /// From the spot under the ankle to the ankle, with the heel lifted.
    static func ankle(_ heel: Float) -> P {
        let c = cos(rad(heel)), d = sin(rad(heel))
        return P(13.68 - 13.68 * c + 5.88 * d, 3.67 + 5.88 * c + 13.68 * d)
    }

    init(_ sketch: FigSketch) {
        s = sketch
        n = sketch.frames.count
        j = sketch.frames.map(FigSketch.Joints.init)
        hip = []; top = []; curl = [Float](repeating: 0, count: n)
        measure()
        touch()
        settle()
    }

    // MARK: Angles

    private mutating func measure() {
        for side in 0..<2 {
            var r: [Float] = [], e: [Float] = [], f: [Float] = [], k: [Float] = [], h: [Float] = [], l: [P] = [], a: [P] = []
            for i in 0..<n {
                let q = j[i], lean = s.frames[i].lean
                func turn(_ v: SIMD2<Float>, after last: Float?) -> Float {
                    var x = FigSketch.angle(v) + lean
                    if let last { x += 360 * ((last - x) / 360).rounded() } else { x = FigSketch.wrap(x); if x < -110 { x += 360 } }
                    return x
                }
                let up = q.elbow[side] - q.shoulder, low = q.hand[side] - q.elbow[side]
                r.append(turn(up, after: r.last))
                e.append(min(150, max(3, FigSketch.wrap(FigSketch.angle(low) - FigSketch.angle(up)))))
                let th = q.knee[side] - q.hip, sh = q.foot[side] - q.knee[side]
                f.append(turn(th, after: f.last))
                k.append(min(148, max(2, -FigSketch.wrap(FigSketch.angle(sh) - FigSketch.angle(th)))))
                h.append(max(0, min(76, (-FigSketch.angle(sh) - 40) * 2)))
                // The straight line from hip to foot and from shoulder to hand, as long as a real leg or arm makes it.
                let v = q.foot[side] - q.hip, w = q.hand[side] - q.shoulder
                let vl = max(0.1, Self.long(v)), wl = max(0.1, Self.long(w))
                l.append(P(v.x, -v.y) / vl * (min(1, vl / 38.1) * Self.leg))
                a.append(P(w.x, -w.y) / wl * min(1, wl / 26.6))
            }
            raise.append(r); elbow.append(e); flex.append(f); knee.append(k); heel.append(h); legs.append(l); arms.append(a)
        }
    }

    // MARK: What touches what

    /// The height on the page of what a point stands on, and its real height.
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

    private func spread(_ p: [SIMD2<Float>]) -> Float {
        var lo = p[0], hi = p[0]
        for q in p { lo = lo.lowHalfMin(q); hi = hi.highHalfMax(q) }
        return Self.long(hi - lo)
    }

    private mutating func touch() {
        let hips = j.map(\.hip), shoulders = j.map(\.shoulder), leans = s.frames.map(\.lean), lean = leans.reduce(0, +) / Float(n)
        // Lying or sitting on something.
        if spread(hips) < 3.5 {
            var pad = false
            for case .incline(let a, let b) in s.props {
                let low = a.y > b.y ? a : b
                if Self.long(low - hips[0]) < 16 { pad = true }
            }
            let under = hips.map { surface($0 + SIMD2(0, 4), slack: 6.5) }
            if pad || under.allSatisfy({ $0 != nil }) {
                rest = pad || abs(lean) <= 60 ? .seat : (lean < 0 ? .back : .front)
                restTop = pad ? 46 : under[0]?.1 ?? 0
            }
        }
        if rest == .none, lean < -40, spread(shoulders) < 4.5, let on = surface(shoulders[0] + SIMD2(0, 4), slack: 7) { bridge = true; bridgeTop = on.1 == 0 ? 0 : 40 }

        for side in 0..<2 {
            let foot = j.map { $0.foot[side] }, kn = j.map { $0.knee[side] }, hand = j.map { $0.hand[side] }
            let shin = (0..<n).map { abs(FigSketch.angle(foot[$0] - kn[$0])) }
            let on = foot.map { surface($0) }
            if kn.allSatisfy({ $0.y > 84 }) && foot.allSatisfy({ $0.y > 82 }) && rest == .none {
                feet[side] = .kneeling; spotTop[side] = 0
            } else if rest != .none && shin.allSatisfy({ $0 > 70 }) {
                feet[side] = .free
            } else if on.allSatisfy({ $0 != nil }) && spread(foot) < 2.6 {
                feet[side] = .planted; spotTop[side] = on[0]?.1
            } else if on.contains(where: { $0 != nil }) { feet[side] = .stepping }

            guard spread(hand) < 2.2 else { continue }
            var kind = Hand.free
            for prop in s.props {
                if case .pullBar(let b) = prop, Self.long(b - hand[0]) < 8 { kind = .bar }
                if case .dipBar(let b) = prop, Self.long(b - hand[0]) < 8 { kind = .dip }
                if case .wall(let x) = prop, abs(x - hand[0].x) < 6 { kind = .wall }
            }
            if kind == .free, let on = surface(hand[0], slack: 4), s.frames[0].gear == .none || side == 1 { kind = .flat; palmTop[side] = on.1 }
            if kind == .free && spread(hips) > 5 && spread(shoulders) > 5 { kind = .held }
            hands[side] = kind
        }
    }

    // MARK: Finding where the body is

    private mutating func settle() {
        let leans = s.frames.map(\.lean)
        for i in 0..<n {
            hip.append(P((j[i].hip.x - j[0].hip.x) * 2.3, (92 - j[i].hip.y) * 2.4))
            top.append(hip[i] + Self.way(leans[i]) * Self.trunk)
        }
        let long: [Float] = hands.map { $0 == .flat || $0 == .wall ? Self.flat : (Self.upper + Self.fore) * 0.995 }
        /// From the hip to where the leg rests: the sole's spot, or the knee.
        func down(_ i: Int, _ side: Int) -> P {
            if feet[side] == .kneeling { return Self.way(180 - (flex[side][i] - leans[i])) * -1 * P(-1, 1) * Self.thigh }
            return legs[side][i] - Self.ankle(heel[side][i])
        }
        let standing = [0, 1].filter { feet[$0] == .planted || feet[$0] == .kneeling }, holding = [0, 1].filter { hands[$0] != .free }
        let restY = restTop + (rest == .front ? 10.8 : 8.6)
        if rest != .none { for i in 0..<n { hip[i].y = restY; top[i] = hip[i] + Self.way(leans[i]) * Self.trunk } }

        for _ in 0..<60 {
            // Where the fixed things are, from where the body wants them.
            for f in standing {
                var c = P()
                for i in 0..<n { c += hip[i] + down(i, f) }
                spot[f] = P(c.x / Float(n), (spotTop[f] ?? 0) + (feet[f] == .kneeling ? 5.6 : 0))
            }
            for h in holding {
                var c = P()
                for i in 0..<n { c += top[i] + arms[h][i] * long[h] }
                palm[h] = P(c.x / Float(n), palmTop[h] ?? c.y / Float(n))
            }
            if bridge { var c: Float = 0; for i in 0..<n { c += top[i].x }; for i in 0..<n { top[i] = P(c / Float(n), bridgeTop + 8.6) } }
            // Where the body is, from where those are.
            for i in 0..<n {
                var d = Self.way(leans[i]), h = P(), t = P()
                for f in standing { h += spot[f] - down(i, f) }
                for q in holding { t += palm[q] - arms[q][i] * long[q] }
                if !standing.isEmpty { h /= Float(standing.count) }
                if !holding.isEmpty { t /= Float(holding.count) }
                if bridge {
                    if !standing.isEmpty { d = (top[i] - h) / max(1, Self.long(top[i] - h)) }
                    hip[i] = top[i] - d * Self.trunk
                } else if rest != .none {
                    top[i] = hip[i] + d * Self.trunk
                } else if !standing.isEmpty && !holding.isEmpty {
                    let toward = (t - h) / Self.trunk * 0.5 + d * 0.5
                    d = toward / max(0.1, Self.long(toward))
                    let c = (h + t) / 2
                    hip[i] = c - d * (Self.trunk / 2); top[i] = c + d * (Self.trunk / 2)
                } else if !standing.isEmpty { hip[i] = h; top[i] = h + d * Self.trunk
                } else if !holding.isEmpty { top[i] = t; hip[i] = t - d * Self.trunk
                } else { top[i] = hip[i] + d * Self.trunk }
                // Nothing may be out of reach.
                guard rest == .none, !bridge else { continue }
                for _ in 0..<3 {
                    for f in standing where feet[f] == .planted {
                        let v = spot[f] + Self.ankle(heel[f][i]) - hip[i], l = Self.long(v)
                        if l > Self.leg { let m = v * (1 - Self.leg / l); hip[i] += m; top[i] += m }
                    }
                    for q in holding {
                        let v = palm[q] - top[i], l = Self.long(v)
                        guard l > long[q] else { continue }
                        top[i] += v * (1 - long[q] / l)
                        let e = top[i] - hip[i], m = e * (1 - Self.trunk / max(1, Self.long(e)))
                        hip[i] += m * 0.5; top[i] -= m * 0.5
                    }
                }
            }
        }

        // Feet that come and go: whichever is on the ground carries the body.
        if standing.isEmpty && holding.isEmpty && rest == .none && !bridge {
            for i in 0..<n {
                var y: Float?
                for f in 0..<2 where feet[f] == .stepping {
                    guard let on = surface(j[i].foot[f]) else { continue }
                    let h = on.1 + Self.ankle(heel[f][i]).y - legs[f][i].y
                    y = max(y ?? h, h)
                }
                if let y { let m = y - hip[i].y; hip[i].y = y; top[i].y += m }
            }
        }
        balance(standing, free: holding.isEmpty)

        // Sitting up from the floor rounds the back; the hips stay down longer.
        if rest == .back || rest == .seat && restTop == 0 {
            let flat = leans.min() ?? -90
            if flat < -75 { for i in 0..<n { curl[i] = min(52, max(0, leans[i] + 90) * 0.8) } }
        }
        // Hanging high enough for the feet to clear the floor.
        var lift: Float = 0
        if standing.isEmpty, !holding.isEmpty, holding.allSatisfy({ palmTop[$0] == nil }), !feet.contains(.stepping) {
            var low = Float.infinity
            for i in 0..<n { for f in 0..<2 { low = min(low, hip[i].y + legs[f][i].y, hip[i].y - 10) } }
            lift = 22 - low
        }
        // In the middle of the picture.
        let from = !standing.isEmpty ? standing.map { spot[$0].x }.reduce(0, +) / Float(standing.count) + 2.5 : (holding.isEmpty ? hip[0].x : palm[holding[0]].x)
        let shift = P(-from, lift)
        for i in 0..<n { hip[i] += shift; top[i] += shift }
        for k in 0..<2 { spot[k].x += shift.x; palm[k] += shift }
    }

    /// Standing freely, the body's weight stays over the feet.
    private mutating func balance(_ standing: [Int], free: Bool) {
        let planted = standing.filter { feet[$0] == .planted }
        guard !planted.isEmpty, planted.count == standing.count, free, rest == .none, !bridge else { return }
        let back = planted.map { spot[$0].x }.min() ?? 0, front = planted.map { spot[$0].x }.max() ?? 0
        for i in 0..<n {
            let trunk = hip[i].x + (top[i].x - hip[i].x) * 0.62
            let arm = top[i].x + (arms[0][i].x + arms[1][i].x) * 0.5 * 30
            let leg = (hip[i].x + (back + front) / 2) / 2
            let weight = trunk * 0.58 + arm * 0.10 + leg * 0.32
            let want = min(max(weight, back + 2), front + 8)
            let m = max(-16, min(16, (want - weight) / 0.84))
            hip[i].x += m; top[i].x += m
            for f in planted {
                let v = spot[f] + Self.ankle(heel[f][i]) - hip[i], l = Self.long(v)
                if l > Self.leg { let k = v * (1 - Self.leg / l); hip[i] += k; top[i] += k }
            }
        }
    }

    // MARK: The movement

    /// Everything about one pose, to blend with the next.
    private func key(_ i: Int) -> SIMD32<Float> {
        var v = SIMD32<Float>(repeating: 0)
        let d = top[i] - hip[i]
        v[0] = hip[i].x; v[1] = hip[i].y; v[2] = deg(atan2(d.x, d.y)); v[3] = curl[i]
        // Upside down and beyond stays continuous.
        v[2] += 360 * ((s.frames[i].lean - v[2]) / 360).rounded()
        for k in 0..<2 {
            v[4 + k] = raise[k][i]; v[6 + k] = elbow[k][i]; v[8 + k] = flex[k][i]; v[10 + k] = knee[k][i]; v[12 + k] = heel[k][i]
            var a = hip[i] + legs[k][i]
            if let on = surface(j[i].foot[k]) { a.y = on.1 + Self.ankle(heel[k][i]).y } else { a.y = max(a.y, 11) }
            v[14 + k * 2] = a.x; v[15 + k * 2] = a.y
        }
        return v
    }

    func move() -> FigMove {
        let keys = (0..<n).map(key), last = Float(n - 1), count = Float(n), round = s.cycle
        let gear = s.frames[0].gear
        let same = (0..<n).allSatisfy { abs(raise[0][$0] - raise[1][$0]) < 14 && abs(elbow[0][$0] - elbow[1][$0]) < 14 }
        let high = raise.flatMap { $0 }.max() ?? 0
        let folds = (elbow[0].max() ?? 0) - (elbow[0].min() ?? 0)
        // A curl turns the palms up; a press or a pull keeps them down.
        let curls = folds > 55 && raise[0].allSatisfy { abs($0) < 48 } && (elbow[0].max() ?? 0) > 105
        let together = same && hands[0] == .free && [.barbell, .handle, .kettle, .wheel].contains(gear)
        let wide: Float = gear == .barbell ? (high > 60 ? 30 : 25.5) : (gear == .kettle ? 5.4 : 14)
        let split = abs(spot[0].x - spot[1].x) > 22 || feet.contains(.stepping)
        let stance: Float = split ? 9.5 : (rest == .none ? 14 : 17)
        let me = self

        var m = s.timed { u in
            let v = FigSketch.between(keys, round ? u * count : u * last, round: round)
            return me.pose(v, gear: gear, together: together, wide: wide, curls: curls, stance: stance)
        }
        if (0..<n).allSatisfy({ i in FigSketch.apart(keys[i], keys[0]) < 1.5 }) {
            m = .hold(pose(keys[0], gear: gear, together: together, wide: wide, curls: curls, stance: stance), seconds: 3.6)
        }
        m.gear = { g in me.equip(g, gear: gear, same: same, wide: wide) }
        let lean = s.frames.map(\.lean).reduce(0, +) / count
        if rest == .back || bridge || lean < -45 { return m.seen(-52, swing: 20, pitch: 13) }
        if lean > 50 && gear != .barbell || rest == .front { return m.seen(-64, swing: 18, pitch: 11) }
        return m.seen(s.cable != nil || hands[0] == .bar ? -58 : -48, swing: 20)
    }

    private func pose(_ v: SIMD32<Float>, gear: FigSketch.Gear, together: Bool, wide: Float, curls: Bool, stance: Float) -> FigPose {
        var p = FigPose()
        let lean = v[2], hips = P(v[0], v[1])
        p.hips = Vec(0, hips.y, hips.x); p.lean = lean - v[3]; p.bend = v[3]
        // The eyes stay ahead when the body tips forward.
        p.chin = rest == .back || lean < -60 ? -6 + v[3] * 0.4 : -min(24, max(0, lean - 12) * 0.32)
        let up = FigMoves.spine(p.lean, p.bend), shoulder = P(up.z, up.y) + hips
        for k in 0..<2 {
            var a = arm(k, v, shoulder, lean, gear: gear, together: together, wide: wide, curls: curls)
            if gear == .none && hands[k] == .free { a.fist = 0.35 }
            if together || hands[0] == .free && gear == .none { a.shrug = 0 }
            let l = leg(k, v, stance)
            if k == 0 { p.armR = a; p.legR = l } else { p.armL = a; p.legL = l }
        }
        if gear == .backBar { FigMoves.barOnBack(&p) }
        if gear == .hipBar {
            p.arms.mode = .grip; p.arms.space = .pelvis; p.arms.at = Vec(31, 7.4, 21.4); p.arms.axis = Vec(-1, 0, 0); p.arms.toward = Vec(1, 0, -0.8); p.arms.wrist = 4; p.arms.fist = 1
        }
        return p
    }

    /// The way an elbow points (in the chest's directions) when the arm reaches `r` degrees forward from hanging.
    private static func elbows(_ r: Float, out: Float) -> Vec { Vec(out, -sin(rad(r)), -cos(rad(r))) }

    private func arm(_ k: Int, _ v: SIMD32<Float>, _ shoulder: P, _ lean: Float, gear: FigSketch.Gear, together: Bool, wide: Float, curls: Bool) -> FigArm {
        var a = FigArm()
        let r = v[4 + k], e = v[6 + k]
        let forward = P(cos(rad(lean)), -sin(rad(lean))), along = Self.way(lean)
        if hands[k] != .free {
            let d = palm[k] - shoulder, ahead = (d * forward).sum(), above = (d * along).sum(), way = deg(atan2(ahead, -above))
            a.toward = Self.elbows(way, out: hands[k] == .dip ? 0.35 : 0.7)
            a.at = Vec(hands[k] == .bar || hands[k] == .dip ? 27 : 24, palm[k].y, palm[k].x)
            switch hands[k] {
            case .flat: a.mode = .flat; a.axis = Vec(0.12, 0, 1); a.palm = Vec(0, -1, 0); a.fist = 0; a.wrist = 0
            case .wall: a.mode = .flat; a.axis = Vec(0.1, 1, 0); a.palm = Vec(0, 0, 1); a.fist = 0
            case .dip: a.mode = .grip; a.axis = Vec(0, 0, 1); a.wrist = 14
            default: a.mode = .grip; a.axis = Vec(-1, 0, 0); a.wrist = 4
            }
            return a
        }
        if together {
            // Both hands on one bar: where the angles put it, clear of the body.
            let q = rad(r), w = rad(r + e)
            var h = P(sin(q), -cos(q)) * Self.upper + P(sin(w), -cos(w)) * Self.fore
            let out = wide - 20.8, l = max(1, Self.long(h))
            h *= max(1, l * l - out * out).squareRoot() / l
            var ahead = h.x, above = h.y
            clear(&ahead, &above, v, shoulder, lean, gear == .kettle ? 5 : 1.6)
            let hand = shoulder + forward * ahead + along * above
            a.mode = .grip; a.at = Vec(wide, hand.y, hand.x); a.wrist = 5
            a.axis = Vec(curls ? 1 : -1, 0, 0)
            a.toward = Self.elbows(deg(atan2(ahead, -above)), out: curls || gear == .handle ? 0.35 : 0.75)
            if gear == .wheel { a.at = Vec(11, 9, hand.x) }
            return a
        }
        // Each hand by itself: a little out from the side, and farther out in a press or a pull.
        let out = 0.15 + 0.5 * ramp(abs(r), 25, 75) * ramp(e, 25, 90)
        let d = Vec(out, -cos(rad(r)), sin(rad(r))).unit
        a.raise = deg(acos(max(-1, min(1, -d.y)))); a.plane = deg(atan2(d.x, d.z)); a.elbow = e
        a.toward = Vec(0, sin(rad(r)), cos(rad(r)))
        a.turn = curls ? 82 : 0
        a.wrist = 5
        return a
    }

    /// Keeps a bar in front of the thighs, the trunk and the face. The hand is measured from the shoulder in the chest's
    /// directions.
    private func clear(_ ahead: inout Float, _ above: inout Float, _ v: SIMD32<Float>, _ shoulder: P, _ lean: Float, _ r: Float) {
        let u = above + Self.trunk                                        // up from the hips
        let front: Float
        if u < 0 { front = 0 } else if u < 46 { front = mix(11, 16.4, ramp(u, 14, 34)) } else { front = mix(16.4, 8, ramp(u, 46, 53)) }
        if u > 0 && u < 53 { ahead = max(ahead, front + r - 2.5) }
        // The face.
        let f = P(ahead - 3.5, above - 26), l = Self.long(f)
        if l < 12 + r { let g = f / max(0.5, l) * (12 + r); ahead = g.x + 3.5; above = g.y + 26 }
        // The thighs, as they are now.
        let forward = P(cos(rad(lean)), -sin(rad(lean))), along = Self.way(lean), hand = shoulder + forward * ahead + along * above
        let hips = P(v[0], v[1])
        for k in 0..<2 {
            let q = lean - v[8 + k], thigh = P(-sin(rad(q)), -cos(rad(q))), d = hand - hips, t = (d * thigh).sum()
            guard t > 0, t < Self.thigh + 4 else { continue }
            let out = P(-thigh.y, thigh.x), off = (d * out).sum(), need = mix(10.5, 7.5, t / Self.thigh) + r
            if off < need && off > -need { let m = out * (need - off); ahead += (m * forward).sum(); above += (m * along).sum() }
        }
    }

    private func leg(_ k: Int, _ v: SIMD32<Float>, _ stance: Float) -> FigLeg {
        var l = FigLeg()
        switch feet[k] {
        case .planted:
            l.at = Vec(stance, spotTop[k] ?? 0, spot[k].x); l.heel = v[12 + k]; l.toeOut = l.heel > 20 ? 2 : 10; l.knee = Vec(0.12, l.heel > 40 ? -0.6 : 0, 0)
        case .kneeling:
            FigMoves.kneel(&l, x: 9.5, z: spot[k].x - 44.2)
        case .stepping:
            // Off the ground the foot hangs from the shin.
            let ankle = P(v[14 + k * 2], v[15 + k * 2]), h = v[12 + k], ground = Self.ankle(h)
            let air = ramp(ankle.y - ground.y, 1, 14), tip = max(-10, min(60, h * 0.8)) * air
            l.tip = tip; l.heel = h * (1 - air); l.toeOut = 5
            let sole = Self.ankle(l.heel) * (1 - air) + P(sin(rad(tip)), cos(rad(tip))) * 9.55 * air
            l.at = Vec(stance, max(0, ankle.y - sole.y), ankle.x - sole.x)
        case .free:
            l.mode = .angles; l.hip = v[8 + k]; l.bend = v[10 + k]; l.out = 3; l.turn = 3; l.point = 24
        }
        return l
    }

    // MARK: Equipment

    private func equip(_ g: FigGear, gear: FigSketch.Gear, same: Bool, wide: Float) {
        switch gear {
        case .barbell: g.barbell()
        case .dumbbells: g.dumbbells()
        case .dumbbell: g.dumbbells([1])
        case .backBar: FigMoves.backBar(g)
        case .hipBar: g.barbell()
        case .kettle:
            g.kettlebell { st in
                // Below the hands, or swung out in line with straight arms.
                let hand = same ? (st.grip[0] + st.grip[1]) / 2 : st.grip[1], elbow = st.joint[Bone.side(1) + Bone.foreArm1]
                let swing = 1 - ramp(st.flex[1], 35, 80)
                let up = mix(Vec(0, 1, 0), (elbow - hand).unit, swing).unit
                return .along(same ? st.grip[0] - st.grip[1] : st.gripAxis[1], at: hand, up: up)
            }
        case .wheel:
            g.moving(FigGear.bar) {
                g.with(.chrome) { g.rod(Vec(-17.5, 0, 0), Vec(17.5, 0, 0), 1.3) }
                g.with(.rubber) { g.rod(Vec(-3.2, 0, 0), Vec(3.2, 0, 0), 9, sides: 44) }
                g.with(.hub) { g.rod(Vec(-3.7, 0, 0), Vec(3.7, 0, 0), 4, sides: 28) }
            }
        case .handle: if same { g.shortBar(half: wide + 8) } else { g.handle(1) }
        case .none: break
        }
        support(g)
        if let c = s.cable { pulley(g, c, same: same) }
        if let l = s.landmine, same {
            let anchor = Vec(0, 6, (l.x - j[0].hip.x) * 2.3 + hip[0].x + (l.x > j[0].hip.x ? 40 : -40))
            g.moving({ st in let m = (st.grip[0] + st.grip[1]) / 2; return .along(m - anchor, at: m) }) {
                g.with(.chrome) { g.rod(Vec(-60, 0, 0), Vec(14, 0, 0), 2.4) }
            }
            g.cable(from: anchor, to: { ($0.grip[0] + $0.grip[1]) / 2 }, 1.4)
            g.post(anchor - Vec(0, 3.5, 0), Vec(34, 5, 34))
        }
    }

    private func support(_ g: FigGear) {
        let h = Vec(0, hip[0].y, hip[0].x), lean = s.frames.map(\.lean).reduce(0, +) / Float(n)
        let ends = hip + top + spot, low = (ends.map(\.x).min() ?? -60) - 34, far = (ends.map(\.x).max() ?? 60) + 34
        switch rest {
        case .back where restTop > 0: g.flatBench(top: restTop, from: h.z - 82, to: h.z + 13)
        case .front where restTop > 0: g.flatBench(top: restTop, from: h.z - 14, to: h.z + 70)
        case .seat where restTop > 0:
            if lean < -14 {
                let u = FigMoves.trunk(Vec(), lean, up: 1, out: 0), o = FigMoves.trunk(Vec(), lean, up: 0, out: 1)
                g.inclineBench(angle: 90 + lean, hinge: h - u * 8 - o * 7.9, back: 80, seat: 36, seatTilt: 6)
            } else { g.flatBench(top: restTop, from: h.z - 24, to: h.z + 22) }
        case .none: break
        default: g.floorMat(from: low, to: far)
        }
        if bridge {
            if bridgeTop > 0 { FigMoves.crossBench(g, z: top[0].x - 13, top: bridgeTop) } else { g.floorMat(from: low, to: far) }
        }
        if feet.contains(.kneeling) || rest == .none && !bridge && abs(lean) > 55 && hands.contains(.flat) && palmTop.contains(0) { g.floorMat(from: low, to: far) }
        // What hands and feet are on.
        if let k = [0, 1].first(where: { hands[$0] == .bar }) { g.pullUpBar(y: palm[k].y, z: palm[k].x) }
        if let k = [0, 1].first(where: { hands[$0] == .dip }) { g.dipBars(y: palm[k].y, from: palm[k].x - 26, to: palm[k].x + 26) }
        if let k = [0, 1].first(where: { hands[$0] == .wall }) { g.wall(z: palm[k].x + 2.5) }
        if hands.contains(.held) { for k in 0..<2 where hands[k] == .held { g.handle(1 - k) } }
        if let k = [0, 1].first(where: { hands[$0] == .flat && (palmTop[$0] ?? 0) > 0 }), rest == .none || restTop == 0 {
            FigMoves.crossBench(g, z: palm[k].x + (lean < 25 ? -10.5 : 4), top: palmTop[k] ?? 44)
        }
        for k in 0..<2 {
            guard feet[k] == .planted, let t = spotTop[k], t > 0 else { continue }
            if k == 1, feet[0] == .planted, abs(spot[0].x - spot[1].x) < 20 { continue }
            if heel[k][0] > 40 || t == 44 { FigMoves.crossBench(g, z: spot[k].x + 13.7, top: t) } else { g.woodBox(Vec(0, t / 2, spot[k].x + 6), Vec(58, t, 42)) }
        }
        if feet.contains(.stepping), let i = (0..<n).first(where: { i in (0..<2).contains { feet[$0] == .stepping && (surface(j[i].foot[$0])?.1 ?? 0) > 0 } }) {
            let k = (surface(j[i].foot[0])?.1 ?? 0) > 0 ? 0 : 1, t = surface(j[i].foot[k])?.1 ?? 30
            g.woodBox(Vec(0, t / 2, hip[i].x + legs[k][i].x + 6), Vec(58, t, 42))
        }
        for case .wall(let x) in s.props where !hands.contains(.wall) {
            let z = hip[0].x + (x - j[0].hip.x) * 2.3
            g.wall(z: x < j[0].hip.x ? min(z, hip[0].x - 15) : max(z, hip[0].x + 30))
        }
    }

    private func pulley(_ g: FigGear, _ c: SIMD2<Float>, same: Bool) {
        let side: Float = c.x >= j[0].hip.x ? 1 : -1, y = min(204, max(15, (92 - c.y) * 2.25)), over = y > 185
        // Out of the way of everything the body does.
        var most: Float = 30
        for i in 0..<n { most = max(most, side * hip[i].x + 24, side * top[i].x + 24, side * (hip[i].x + legs[0][i].x) + 18) }
        let post = side * max(over ? 82 : 74, most + (over ? 40 : 30)), at = Vec(0, y, post - side * (over ? 36 : 20))
        let hold: (FigState) -> Vec = { st in same ? (st.grip[0] + st.grip[1]) / 2 : st.grip[1] }
        g.behind { g.tower(at: Vec(0, 0, post), height: max(216 * (over ? 1 : 0.75), y + 14), arm: at, pulled: { st in max(0, (hold(st) - at).length - 48) }, facing: Vec(0, 0, -side)) }
        g.cable(from: at, to: hold)
    }
}

private extension SIMD2 where Scalar == Float {
    func lowHalfMin(_ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2(Swift.min(x, b.x), Swift.min(y, b.y)) }
    func highHalfMax(_ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2(Swift.max(x, b.x), Swift.max(y, b.y)) }
}

private extension FigSketch {
    static func apart(_ a: SIMD32<Float>, _ b: SIMD32<Float>) -> Float { let d = a - b; return (d * d).sum().squareRoot() }
}
