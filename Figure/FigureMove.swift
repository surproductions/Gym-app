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

    /// A repetition: rest, go out, hold, come back. `path` gives the pose for how far along it is, from 0 to 1; speed
    /// eases in and out by itself.
    static func rep(out: Float = 1.4, hold: Float = 0.3, back: Float = 1.1, rest: Float = 0.4, _ path: @escaping (Float) -> FigPose) -> FigMove {
        FigMove(seconds: rest + out + hold + back) { t in
            var u: Float = 0
            if t < rest { u = 0 } else if t < rest + out { u = ease((t - rest) / out) } else if t < rest + out + hold { u = 1 } else { u = 1 - ease((t - rest - out - hold) / back) }
            return path(u)
        }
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
        FigMove(seconds: seconds) { t in
            let b = 0.5 - 0.5 * cos(2 * .pi * t / seconds)
            return p.with { $0.bend += 1.4 * b; $0.hips.y += 0.25 * b }
        }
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

    /// - Parameters:
    ///   - turns: the sides it will be watched from, in degrees around the figure.
    ///   - margin: how much of the picture to leave free around it.
    init(_ move: FigMove, _ body: FigureBody, gear: FigGear, turns: [Float], pitch: Float, aspect: Float, margin: Float = 0.06, samples: Int = 9) {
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
