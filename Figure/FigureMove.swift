import Foundation

/// One exercise: how the body moves through a repetition, the equipment, and the best side to watch it from.
struct FigMove {
    /// Names it for caches: the same name always draws the same thing.
    var id = ""
    /// How long one repetition takes.
    var seconds: Float
    /// The pose, given the time since the repetition began.
    var pose: (Float) -> FigPose
    var gear: (FigGear) -> Void = { _ in }
    /// The side to watch from (0 front, −90 from its right, 180 behind), how far the slow turn swings either way, and
    /// how much from above.
    var yaw: Float = -42
    var swing: Float = 22
    var pitch: Float = 8
    /// For a repetition: how far along it is at a time, 0 to 1. The pose depends on nothing else, so a few pictures
    /// along the way make the whole loop.
    var progress: ((Float) -> Float)?
    /// Whether it only holds a position.
    var still = false
    /// The moment that shows best what it is.
    var best: Float = 0

    /// A repetition: rest, go out, hold, come back. `path` gives the pose for how far along it is, from 0 to 1; speed
    /// eases in and out by itself.
    static func rep(out: Float = 1.4, hold: Float = 0.3, back: Float = 1.1, rest: Float = 0.4, _ path: @escaping (Float) -> FigPose) -> FigMove {
        let along: (Float) -> Float = { t in
            if t < rest { return 0 }
            if t < rest + out { return ease((t - rest) / out) }
            return t < rest + out + hold ? 1 : 1 - ease((t - rest - out - hold) / back)
        }
        var m = FigMove(seconds: rest + out + hold + back) { t in path(along(t)) }
        m.progress = along
        m.best = rest + out + hold / 2
        return m
    }

    /// From one pose to another and back.
    static func rep(_ a: FigPose, _ b: FigPose, out: Float = 1.4, hold: Float = 0.3, back: Float = 1.1, rest: Float = 0.4) -> FigMove {
        rep(out: out, hold: hold, back: back, rest: rest) { u in a * (1 - u) + b * u }
    }

    /// Goes round without stopping; `path` gets the phase from 0 to 1.
    static func cycle(seconds: Float, _ path: @escaping (Float) -> FigPose) -> FigMove {
        FigMove(seconds: seconds) { t in path(t / seconds) }
    }

    /// Poses at moments, joined smoothly: it stops at each one, except those that flow.
    static func steps(_ keys: [(at: Float, pose: FigPose, flows: Bool)], seconds: Float) -> FigMove {
        FigMove(seconds: seconds) { t in blend(keys, seconds, t) }
    }

    /// A held position that breathes.
    static func hold(_ p: FigPose, seconds: Float = 3.6) -> FigMove {
        var m = FigMove(seconds: seconds) { t in
            let b = 0.5 - 0.5 * cos(2 * .pi * t / seconds)
            return p.with { $0.bend += 1.4 * b; $0.hips.y += 0.25 * b }
        }
        m.still = true
        return m
    }

    /// Slow at both ends, like a controlled lift.
    static func ease(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * t * (t * (6 * t - 15) + 10) * 0.45 + t * t * (3 - 2 * t) * 0.55 }

    private static func blend(_ keys: [(at: Float, pose: FigPose, flows: Bool)], _ seconds: Float, _ t: Float) -> FigPose {
        let n = keys.count
        guard n > 1 else { return keys[0].pose }
        var i = n - 1
        for k in 0..<n where keys[k].at <= t { i = k }
        func key(_ k: Int) -> (FigPose, Float, Bool) {
            let m = ((k % n) + n) % n
            return (keys[m].pose, keys[m].at + Float((k - m) / n) * seconds, keys[m].flows)
        }
        let (a, ta, fa) = key(i), (b, tb, fb) = key(i + 1)
        let h = max(0.0001, tb - ta), u = min(1, max(0, (t - ta) / h)), u2 = u * u, u3 = u2 * u
        var p = a * (2 * u3 - 3 * u2 + 1) + b * (3 * u2 - 2 * u3)
        func slope(_ k: Int) -> FigPose {
            let (p0, t0, _) = key(k - 1), (p1, t1, _) = key(k + 1)
            return (p1 + p0 * -1) * (1 / max(0.0001, t1 - t0))
        }
        if fa { p = p + slope(i) * ((u3 - 2 * u2 + u) * h) }
        if fb { p = p + slope(i + 1) * ((u3 - u2) * h) }
        return p
    }

    func seen(_ yaw: Float, swing: Float = 22, pitch: Float = 8) -> FigMove { var m = self; m.yaw = yaw; m.swing = swing; m.pitch = pitch; return m }
    func with(_ g: @escaping (FigGear) -> Void) -> FigMove { var m = self; m.gear = g; return m }
    func named(_ id: String) -> FigMove { var m = self; m.id = id; return m }

    /// The body at a moment (any time; it repeats).
    func state(_ body: FigureBody, at time: Double) -> FigState {
        var t = Float(time.truncatingRemainder(dividingBy: Double(seconds)))
        if t < 0 { t += seconds }
        var st = body.solve(pose(t))
        st.phase = t / seconds
        return st
    }
}

/// Where to stand to see a whole exercise: found once from everything it does.
struct FigView {
    var target: Vec
    var distance: Float

    init(_ move: FigMove, _ body: FigureBody, gear: FigGear, turns: [Float], pitch: Float, aspect: Float, margin: Float = 0.06) {
        self.init(Self.space(move, body, gear: gear), turns: turns, pitch: pitch, aspect: aspect, margin: margin)
    }

    /// The room an exercise takes: balls around the body and the corners of the equipment, all through a repetition.
    static func space(_ move: FigMove, _ body: FigureBody, gear: FigGear, samples: Int = 9) -> [(Vec, Float)] {
        var pts: [(Vec, Float)] = []
        for k in 0..<samples {
            let st = move.state(body, at: Double(move.seconds) * Double(k) / Double(samples))
            for l in body.limbs { pts.append((st.place(l.a, on: l.bone, body), l.ra)); pts.append((st.place(l.b, on: l.end, body), l.rb)) }
            pts.append((st.place(body.crown, on: Bone.head, body), 1))
            for s in gear.solids where s.framed && (k == 0 || s.part != 0) {
                let m = gear.parts[s.part](st)
                switch s.shape {
                case .rod(let a, let b, let r):
                    let d = (b - a).unit, u = (abs(d.y) < 0.9 ? Vec(0, 1, 0) : Vec(1, 0, 0)).across(d).unit, v = d.cross(u)
                    for e in [a, b] { for q in [u, v, -u, -v] { pts.append((m.point(e + q * r), 0)) } }
                case .box(let h, let t):
                    for i in 0..<8 { pts.append((m.point(s.center + t * (h * Vec(i & 1 == 0 ? 1 : -1, i & 2 == 0 ? 1 : -1, i & 4 == 0 ? 1 : -1))), 0)) }
                }
            }
        }
        return pts
    }

    /// - Parameters:
    ///   - turns: the sides it will be watched from, in degrees around the figure.
    ///   - margin: how much of the picture to leave free around it.
    init(_ pts: [(Vec, Float)], turns: [Float], pitch: Float, aspect: Float, margin: Float = 0.06) {
        // For each side: slide the camera until everything fits, then keep the farthest and the average middle.
        let tall = tan(rad(FigCamera.angle) / 2) * (1 - margin * 2), wide = tall * aspect
        var lo = Vec(repeating: .infinity), hi = Vec(repeating: -.infinity)
        for (p, r) in pts { lo = Vec(min(lo.x, p.x - r), min(lo.y, p.y - r), min(lo.z, p.z - r)); hi = Vec(max(hi.x, p.x + r), max(hi.y, p.y + r), max(hi.z, p.z + r)) }
        var at = (lo + hi) / 2, dist: Float = 0
        for _ in 0..<4 {
            dist = 0
            var shift = Vec()
            for y in turns {
                let c = FigCamera(target: at, distance: 1, yaw: y, pitch: pitch)
                let f = -c.toEye, right = f.cross(Vec(0, 1, 0)).unit, up = right.cross(f)
                var need: Float = 0, l: Float = .infinity, rr: Float = -.infinity, b: Float = .infinity, t: Float = -.infinity
                for (p, r) in pts {
                    let d = p - at, x = d.dot(right), h = d.dot(up), depth = d.dot(f)
                    need = max(need, max((abs(x) + r) / wide, (abs(h) + r) / tall) - depth)
                    l = min(l, (x - r)); rr = max(rr, x + r); b = min(b, h - r); t = max(t, h + r)
                }
                dist = max(dist, need)
                shift += (right * ((l + rr) / 2) + up * ((b + t) / 2)) / Float(turns.count)
            }
            at += shift * 0.8
        }
        target = at
        distance = dist
    }
}

/// The camera for one exercise in a picture of one shape. Through the slow turn it stays put, so nothing seems to grow or
/// shrink; turned farther by a finger it moves back or in until everything still fits.
struct FigOrbit {
    private let move: FigMove
    private let base: FigView
    private var ring: [FigView] = []
    private static let steps = 12

    init(_ move: FigMove, _ body: FigureBody, gear: FigGear, aspect: Float, margin: Float = 0.06, allRound: Bool = true) {
        self.move = move
        let pts = FigView.space(move, body, gear: gear)
        base = FigView(pts, turns: allRound ? [move.yaw - move.swing, move.yaw, move.yaw + move.swing] : [move.yaw], pitch: move.pitch, aspect: aspect, margin: margin)
        guard allRound else { return }
        for k in 0..<Self.steps { ring.append(FigView(pts, turns: [Float(k) * 360 / Float(Self.steps)], pitch: move.pitch, aspect: aspect, margin: margin + 0.015)) }
    }

    /// The middle of everything, for the shadow on the floor.
    var middle: Vec { base.target }

    func camera(yaw: Float) -> FigCamera {
        var away = (yaw - move.yaw).truncatingRemainder(dividingBy: 360)
        if away > 180 { away -= 360 }; if away < -180 { away += 360 }
        let far = ramp(abs(away), move.swing, move.swing + 45)
        var v = base
        if far > 0, !ring.isEmpty {
            let n = Float(Self.steps)
            var at = (yaw / 360 * n).truncatingRemainder(dividingBy: n)
            if at < 0 { at += n }
            let i = Int(at) % Self.steps, j = (i + 1) % Self.steps, t = ramp(at - Float(Int(at)), 0, 1)
            let a = ring[i], b = ring[j]
            v.target = mix(base.target, mix(a.target, b.target, t), far)
            v.distance = mix(base.distance, max(base.distance * 0.92, mix(a.distance, b.distance, t)), far)
        }
        return FigCamera(target: v.target, distance: v.distance, yaw: yaw, pitch: move.pitch)
    }
}
