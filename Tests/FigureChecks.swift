import Foundation
// Also built by itself, together with the Figure folder: Tools/figure/check.sh.
#if canImport(GymLog)
@testable import GymLog
#endif

/// Moves the figure's real skin through an exercise and measures anything that shouldn't happen: a body part inside a
/// bench, a bar inside the body, a hand short of its handle, a joint bent too far or a sudden jump.
final class FigureChecks {
    enum Part: Int, CaseIterable { case torso, head, upperArmL, upperArmR, forearmL, forearmR, handL, handR, thighL, thighR, shinL, shinR, footL, footR
        var isHand: Bool { self == .handL || self == .handR }
        var isFoot: Bool { self == .footL || self == .footR }
    }
    struct Finding { var what: String; var amount: Float; var time: Float }

    let body: FigureBody
    private var rest: [Vec] = [], normal: [Vec] = [], bones: [SIMD4<Int32>] = [], weights: [SIMD4<Float>] = []
    private(set) var part: [Part] = []
    private var pull: [Float] = []
    /// Points by part, and a thinner set for the slower body-against-body test.
    private var byPart: [[Int]] = [], thin: [[Int]] = []

    init(_ body: FigureBody) {
        self.body = body
        func partOf(_ b: Int) -> Part {
            if b <= Bone.chest { return .torso }
            if b <= Bone.head { return .head }
            let s = b >= Bone.side(1) ? 1 : 0, o = b - Bone.side(s)
            switch o {
            case 0...1: return .torso
            case 2...3: return s == 0 ? .upperArmL : .upperArmR
            case 4...5: return s == 0 ? .forearmL : .forearmR
            case 6...21: return s == 0 ? .handL : .handR
            case 22...23: return s == 0 ? .thighL : .thighR
            case 24...25: return s == 0 ? .shinL : .shinR
            default: return s == 0 ? .footL : .footR
            }
        }
        let n = body.vertexCount
        body.vertices.withUnsafeBytes { d in
            for i in 0..<n {
                let o = i * FigureBody.vertexSize
                func s16(_ k: Int) -> Float { Float(d.loadUnaligned(fromByteOffset: o + k, as: Int16.self)) }
                rest.append(Vec(s16(0), s16(2), s16(4)) * (FigureBody.scale / 32767) + FigureBody.middle)
                normal.append(Vec(s16(8), s16(10), s16(12)) / 32767)
                pull.append(Float(Int(d.loadUnaligned(fromByteOffset: o + 14, as: Int16.self)) >> 4) / 255)
                bones.append(SIMD4(Int32(d[o + 16]), Int32(d[o + 17]), Int32(d[o + 18]), Int32(d[o + 19])))
                weights.append(SIMD4(Float(d[o + 20]), Float(d[o + 21]), Float(d[o + 22]), Float(d[o + 23])) / 255)
                part.append(partOf(Int(d[o + 16])))
            }
        }
        for p in Part.allCases { let l = (0..<n).filter { part[$0] == p }; byPart.append(l); thin.append(l.enumerated().filter { $0.offset % 3 == 0 }.map { $0.element }) }
    }

    /// The skin's points and directions in a pose (the same blending as on the graphics chip).
    func skin(_ st: FigState) -> (p: [Vec], n: [Vec]) {
        var q = [SIMD4<Float>](), d = [SIMD4<Float>](), turns = [Quat](), shifts = [Vec]()
        for b in 0..<Bone.count {
            let r = st.turn[b].unit, t = st.joint[b] - r * body.joint[b]
            turns.append(r); shifts.append(t); q.append(r.v); d.append((Quat(v: SIMD4(t.x, t.y, t.z, 0)) * r).v * 0.5)
        }
        var out = [Vec](repeating: Vec(), count: rest.count), dir = out
        for i in rest.indices {
            let b = bones[i], w = weights[i], first = q[Int(b[0])]
            var a = SIMD4<Float>(repeating: 0), e = a
            for k in 0..<4 where w[k] > 0 {
                let x = q[Int(b[k])], s = (x * first).sum() < 0 ? -w[k] : w[k]
                a += x * s; e += d[Int(b[k])] * s
            }
            let l = (a * a).sum().squareRoot()
            a /= l; e /= l
            let v = Vec(a.x, a.y, a.z), t = Vec(e.x, e.y, e.z), r = Quat(v: a)
            out[i] = r * rest[i] + (t * a.w - v * e.w + v.cross(t)) * 2
            dir[i] = r * normal[i]
            if pull[i] > 0 {
                var flat = Vec(), facing = Vec()
                for k in 0..<4 where w[k] > 0 {
                    let q = turns[Int(b[k])]
                    flat += (q * rest[i] + shifts[Int(b[k])]) * w[k]; facing += (q * normal[i]) * w[k]
                }
                out[i] = mix(out[i], flat, pull[i]); dir[i] = mix(dir[i], facing, pull[i]).unit
            }
        }
        return (out, dir)
    }

    /// How far a point is outside a solid (negative: inside it).
    static func distance(_ p: Vec, _ s: FigGear.Solid, _ m: Mat4) -> Float {
        switch s.shape {
        case .rod(let a, let b, let r):
            let p0 = m.point(a), p1 = m.point(b), ab = p1 - p0, l = ab.length
            let u = ab / max(l, 0.001), along = (p - p0).dot(u), off = ((p - p0) - u * along).length - r
            let past = max(-along, along - l)
            return past > 0 && off > 0 ? (past * past + off * off).squareRoot() : max(past, off)
        case .box(let h, let t):
            let d = p - m.point(s.center)
            let x = m.direction(t * Vec(1, 0, 0)).unit, y = m.direction(t * Vec(0, 1, 0)).unit, z = m.direction(t * Vec(0, 0, 1)).unit
            let q = Vec(abs(d.dot(x)) - h.x, abs(d.dot(y)) - h.y, abs(d.dot(z)) - h.z)
            let o = Vec(max(q.x, 0), max(q.y, 0), max(q.z, 0)).length
            return o + min(max(q.x, max(q.y, q.z)), 0)
        }
    }

    /// The lines that run through a solid, and how far it reaches around them.
    static func lines(_ s: FigGear.Solid, _ m: Mat4) -> ([(Vec, Vec)], Float) {
        switch s.shape {
        case .rod(let a, let b, let r):
            let p = m.point(a), q = m.point(b)
            // A wide disc: its middle and four spokes.
            guard r > (q - p).length else { return ([(p, q)], min(r, 3)) }
            let d = (q - p).unit, u = (abs(d.y) < 0.9 ? Vec(0, 1, 0) : Vec(1, 0, 0)).cross(d).unit, v = d.cross(u), c = (p + q) / 2
            return ([(c - u * r, c + u * r), (c - v * r, c + v * r)], (q - p).length / 2)
        case .box(let h, let t):
            let axes = [(h.x, m.direction(t * Vec(1, 0, 0)).unit), (h.y, m.direction(t * Vec(0, 1, 0)).unit), (h.z, m.direction(t * Vec(0, 0, 1)).unit)].sorted { $0.0 > $1.0 }
            let c = m.point(s.center), long = axes[0].1 * axes[0].0, wide = axes[1].1 * axes[1].0
            return ([(c - long, c + long), (c - long + wide * 0.8, c + long + wide * 0.8), (c - long - wide * 0.8, c + long - wide * 0.8)], min(axes[2].0, 3))
        }
    }

    /// How deep something may press in before it looks wrong.
    static func allowance(_ part: Part, _ m: FigGear.Material) -> Float {
        switch m {
        case .pad: return 2.6
        case .mat, .belt, .wood, .wall: return part.isHand || part.isFoot ? 0.9 : 1.6
        default: return part.isHand ? 1.2 : 0.8
        }
    }

    /// Which parts are tested against which: arms and hands against everything they could pass through.
    private static let pairs: [(Part, [Part], Float)] = {
        var l: [(Part, [Part], Float)] = []
        for (h, f, u, oh, of, ou) in [(Part.handL, Part.forearmL, Part.upperArmL, Part.handR, Part.forearmR, Part.upperArmR), (.handR, .forearmR, .upperArmR, .handL, .forearmL, .upperArmL)] {
            l.append((h, [.torso, .head, .thighL, .thighR, .shinL, .shinR, of, ou], 1.3)); l.append((h, [oh], 1.0))
            l.append((f, [.torso, .head, .thighL, .thighR, .shinL, .shinR, of, ou], 1.7))
            l.append((u, [.head, .thighL, .thighR], 1.8))
        }
        l.append((.shinL, [.shinR, .footR], 1.2)); l.append((.footL, [.shinR, .footR], 1.0)); l.append((.footR, [.shinL], 1.0))
        l.append((.head, [.thighL, .thighR, .shinL, .shinR], 1.0))
        return l
    }()

    /// Everything wrong with one exercise.
    func check(_ move: FigMove, frames: Int = 24, contacts: Bool = false) -> (findings: [Finding], notes: [String]) {
        let gear = FigGear(); move.gear(gear)
        var worst: [String: Finding] = [:], near: [String: (Float, Float)] = [:]
        func note(_ k: String, _ v: Float, _ over: Float, _ t: Float) {
            guard over > 0 else { return }
            if worst[k].map({ $0.amount < v }) ?? true { worst[k] = Finding(what: k, amount: v, time: t) }
        }
        for f in 0..<frames {
            let t = move.seconds * Float(f) / Float(frames), st = move.state(body, at: Double(t))
            let (p, n) = skin(st)
            for (i, name) in ["left hand", "right hand", "left foot", "right foot"].enumerated() { note("\(name) can't reach", st.short[i], st.short[i] - 0.6, t) }
            for (i, name) in ["left elbow", "right elbow", "left knee", "right knee"].enumerated() { note("\(name) bent too far", st.flex[i], st.flex[i] - (i < 2 ? 156 : 152), t) }
            // Where each part is, roughly, to skip what's far away.
            var mid = [Vec](), rad = [Float]()
            for l in byPart {
                var lo = Vec(repeating: .infinity), hi = -lo
                for i in l { lo = Vec(min(lo.x, p[i].x), min(lo.y, p[i].y), min(lo.z, p[i].z)); hi = Vec(max(hi.x, p[i].x), max(hi.y, p[i].y), max(hi.z, p[i].z)) }
                mid.append((lo + hi) / 2); rad.append((hi - lo).length / 2)
            }
            for q in Part.allCases {
                var low: Float = 0
                for i in byPart[q.rawValue] { low = min(low, p[i].y) }
                note("\(q) through the floor", -low, -low - (q.isFoot ? 0.5 : (q.isHand ? 0.9 : 1.4)), t)
            }
            let place = gear.parts.map { $0(st) }
            for s in gear.solids {
                let m = place[s.part]
                var c = m.point(s.center), r: Float
                switch s.shape {
                case .rod(let a, let b, let rr): c = (m.point(a) + m.point(b)) / 2; r = (m.point(a) - m.point(b)).length / 2 + rr
                case .box(let h, _): r = h.length
                }
                for q in Part.allCases where (mid[q.rawValue] - c).length < r + rad[q.rawValue] + 1 {
                    if q.isHand {
                        // What the hand holds goes through it.
                        let g = q == .handL ? 0 : 1
                        if Self.distance(st.grip[g], s, m) < 0.6 { continue }
                    }
                    var best: Float = .infinity
                    for i in byPart[q.rawValue] { best = min(best, Self.distance(p[i], s, m)) }
                    note("\(q) into \(s.material)", -best, -best - Self.allowance(q, s.material), t)
                    if contacts && best < 3 { let k = "\(q)–\(s.material)#\(s.part)"; let o = near[k] ?? (.infinity, -.infinity); near[k] = (min(o.0, best), max(o.1, best)) }
                }
            }
            // And the other way round: cables, ropes, bars and tubes are too thin to touch much skin, so walk along each
            // one and see whether there is body all around it.
            for s in gear.solids {
                let m = place[s.part], (lines, thick) = Self.lines(s, m)
                var walk: [Vec] = []
                for (a, b) in lines {
                    let steps = max(1, Int(((b - a).length / 1.5).rounded(.up)))
                    for k in 0...steps {
                        let x = a + (b - a) * (Float(k) / Float(steps))
                        if Part.allCases.contains(where: { (x - mid[$0.rawValue]).length < rad[$0.rawValue] }) { walk.append(x) }
                    }
                }
                guard !walk.isEmpty else { continue }
                var lo = Vec(repeating: .infinity), hi = -lo
                for x in walk { lo = Vec(min(lo.x, x.x), min(lo.y, x.y), min(lo.z, x.z)); hi = Vec(max(hi.x, x.x), max(hi.y, x.y), max(hi.z, x.z)) }
                lo -= Vec(repeating: 13); hi += Vec(repeating: 13)
                let close = p.indices.filter { let v = p[$0]; return v.x > lo.x && v.y > lo.y && v.z > lo.z && v.x < hi.x && v.y < hi.y && v.z < hi.z }
                guard !close.isEmpty else { continue }
                var deep = [Float](repeating: 0, count: Part.allCases.count)
                for x in walk {
                    var d: Float = 400, at = -1
                    for j in close { let e = p[j] - x, k = (e * e).sum(); if k < d { d = k; at = j } }
                    guard at >= 0 else { continue }
                    let e = p[at] - x, v = e.dot(n[at])
                    if v > 0 && v > e.length * 0.6 { deep[part[at].rawValue] = max(deep[part[at].rawValue], v + thick) }
                }
                for q in Part.allCases where !q.isHand { note("\(s.material) through \(q)", deep[q.rawValue], deep[q.rawValue] - Self.allowance(q, s.material), t) }
            }
            // Body against body: how far a point is behind the nearest skin of the other part.
            for (a, others, ok) in Self.pairs {
                for b in others where (mid[a.rawValue] - mid[b.rawValue]).length < rad[a.rawValue] + rad[b.rawValue] {
                    let mine = thin[a.rawValue].filter { (p[$0] - mid[b.rawValue]).length < rad[b.rawValue] + 1 }
                    guard !mine.isEmpty else { continue }
                    var lo = Vec(repeating: .infinity), hi = -lo
                    for i in mine { lo = Vec(min(lo.x, p[i].x), min(lo.y, p[i].y), min(lo.z, p[i].z)); hi = Vec(max(hi.x, p[i].x), max(hi.y, p[i].y), max(hi.z, p[i].z)) }
                    lo -= Vec(repeating: 5); hi += Vec(repeating: 5)
                    let theirs = byPart[b.rawValue].filter { let v = p[$0]; return v.x > lo.x && v.y > lo.y && v.z > lo.z && v.x < hi.x && v.y < hi.y && v.z < hi.z }
                    guard !theirs.isEmpty else { continue }
                    var deep: Float = 0
                    for i in mine {
                        var d: Float = 30, at = -1
                        for j in theirs { let e = p[i] - p[j], k = (e * e).sum(); if k < d { d = k; at = j } }
                        if at >= 0 { let e = p[at] - p[i]; let v = e.dot(n[at]); if v > 0 && v > e.length * 0.6 { deep = max(deep, v) } }
                    }
                    note("\(a) inside \(b)", deep, deep - ok, t)
                }
            }
        }
        // Jumps: each bone's turn from picture to picture, compared with the moments around it.
        let fine = 90
        var states: [FigState] = []
        for f in 0..<fine { states.append(move.state(body, at: Double(move.seconds) * Double(f) / Double(fine))) }
        let dt = move.seconds / Float(fine)
        for b in 0..<Bone.count {
            var speed = [Float](repeating: 0, count: fine)
            for f in 0..<fine {
                let a = states[f].turn[b].unit, c = states[(f + 1) % fine].turn[b].unit
                speed[f] = 2 * deg(acos(min(1, abs((a.v * c.v).sum())))) / dt
            }
            for f in 0..<fine {
                let around = (speed[(f + fine - 2) % fine] + speed[(f + 2) % fine]) / 2
                if speed[f] > 900 || speed[f] > around * 3 + 260 { note("bone \(b) jumps", speed[f], 1, Float(f) * dt) }
            }
        }
        let notes = near.sorted { $0.key < $1.key }.map { "\($0.key) \(String(format: "%.1f…%.1f", $0.value.0, $0.value.1))" }
        return (worst.values.sorted { $0.amount > $1.amount }, notes)
    }
}
