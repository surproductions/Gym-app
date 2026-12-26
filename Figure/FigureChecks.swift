import Foundation

/// Moves the figure's real skin through an exercise and measures anything that shouldn't happen: a body part inside a
/// bench, a bar inside the body, a hand short of its handle, a joint bent too far or a sudden jump. The app's own
/// movements go through it when they're made (Tools/figure/check.sh, and the tests); one Claude made for an exercise of
/// your own goes through it on the phone, before it's shown.
final class FigureChecks {
    enum Part: Int, CaseIterable { case torso, head, upperArmL, upperArmR, forearmL, forearmR, handL, handR, thighL, thighR, shinL, shinR, footL, footR
        var isHand: Bool { self == .handL || self == .handR }
        var isFoot: Bool { self == .footL || self == .footR }
        var isLowerLeg: Bool { isFoot || self == .shinL || self == .shinR }
        var plain: String {
            switch self {
            case .torso: "torso"
            case .head: "head"
            case .upperArmL, .upperArmR: "upper arm"
            case .forearmL, .forearmR: "forearm"
            case .handL, .handR: "hand"
            case .thighL, .thighR: "thigh"
            case .shinL, .shinR: "shin"
            case .footL, .footR: "foot"
            }
        }
    }
    /// `plain` says it without naming sides or materials.
    struct Finding { var what: String; var amount: Float; var time: Float; var plain: String }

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

    /// What carries the body at one moment: how far the places it touches reach, seen from above.
    private struct Hold {
        /// `pinned`: the lower legs are held down by a pad from above, so the body can lean out without tipping over.
        var held = false, pinned = false
        var lo = Vec(repeating: .infinity), hi = Vec(repeating: -.infinity)
        var touches: Bool { lo.x <= hi.x }
        mutating func touch(_ v: Vec) { lo = Vec(min(lo.x, v.x), 0, min(lo.z, v.z)); hi = Vec(max(hi.x, v.x), 0, max(hi.z, v.z)) }
        /// How far a point is outside of them.
        func outside(_ c: Vec) -> Float { touches ? max(max(lo.z - c.z, c.z - hi.z), max(lo.x - c.x, c.x - hi.x)) : 0 }
    }

    /// How much of the body's weight each part is.
    private static let weight: [Float] = Part.allCases.map { q in
        switch q {
        case .torso: 0.497
        case .head: 0.081
        case .upperArmL, .upperArmR: 0.028
        case .forearmL, .forearmR: 0.016
        case .handL, .handR: 0.006
        case .thighL, .thighR: 0.1
        case .shinL, .shinR: 0.0465
        case .footL, .footR: 0.0145
        }
    }

    /// Which parts of the equipment stay where they are for the whole repetition.
    private static func standing(_ gear: FigGear, _ states: [FigState]) -> [Bool] {
        let spots = [Vec(), Vec(100, 0, 0), Vec(0, 100, 0)]
        return gear.parts.map { place in
            let first = place(states[0])
            return stride(from: 6, to: states.count, by: 7).allSatisfy { k in
                let m = place(states[k])
                return spots.allSatisfy { (m.point($0) - first.point($0)).length < 0.3 }
            }
        }
    }

    private static func lowest(_ s: FigGear.Solid, _ m: Mat4) -> Float {
        switch s.shape {
        case .rod(let a, let b, let r): return min(m.point(a).y, m.point(b).y) - r
        case .box(let h, _): return m.point(s.center).y - max(h.x, max(h.y, h.z))
        }
    }

    /// The longest unbroken stretch, also past the end of the repetition.
    private static func longest(_ l: [Bool]) -> (count: Int, from: Int) {
        var best = (count: 0, from: 0), run = 0
        for i in 0..<(l.count * 2) {
            run = l[i % l.count] ? run + 1 : 0
            if run > best.count { best = (min(run, l.count), (i - run + 1) % l.count) }
        }
        return best
    }

    /// How far a thigh is folded up in front of the hips, bent back behind them and spread to the side, in degrees from
    /// hanging straight down.
    func hip(_ side: Int, _ st: FigState) -> (fold: Float, back: Float, out: Float) {
        let b = Bone.side(side), d = (st.turn[Bone.pelvis].inverse * (st.joint[b + Bone.shin1] - st.joint[b + Bone.thigh1])).unit
        let turned = deg(acos(max(-1, min(1, -d.y)))), out = deg(asin(max(-1, min(1, side == 0 ? d.x : -d.x))))
        return d.z >= 0 ? (turned, 0, out) : (0, deg(atan2(-d.z, max(0.001, -d.y))), out)
    }

    /// How far the fastest joint, hand or piece of equipment gets from one moment to another, in centimeters.
    func travel(_ move: FigMove, _ gear: FigGear, from a: Double, to b: Double) -> Float {
        let u = move.state(body, at: a), v = move.state(body, at: b)
        var far: Float = 0
        for i in 0..<Bone.count { far = max(far, (u.joint[i] - v.joint[i]).length) }
        for s in 0..<2 { far = max(far, (u.grip[s] - v.grip[s]).length) }
        for s in gear.solids {
            let m = gear.parts[s.part](u), n = gear.parts[s.part](v)
            var ends = [s.center]
            if case .rod(let p, let q, _) = s.shape { ends = [p, q] }
            for e in ends { far = max(far, (m.point(e) - n.point(e)).length) }
        }
        return far
    }

    /// Everything wrong with one exercise.
    /// - Parameter slack: how many more centimeters to let pass everywhere.
    func check(_ move: FigMove, frames: Int = 24, slack: Float = 0, contacts: Bool = false) -> (findings: [Finding], notes: [String]) {
        let gear = FigGear(); move.gear(gear)
        // The whole repetition in small steps: for jumps, and to tell what stands still.
        let fine = 90, states = (0..<fine).map { move.state(body, at: Double(move.seconds) * Double($0) / Double(fine)) }
        let fixed = Self.standing(gear, states)
        var steady: [(held: Bool, off: Float)] = []
        var worst: [String: Finding] = [:], near: [String: (Float, Float)] = [:]
        func note(_ k: String, _ v: Float, _ over: Float, _ t: Float, _ plain: String) {
            guard over > slack else { return }
            if worst[k].map({ $0.amount < v }) ?? true { worst[k] = Finding(what: k, amount: v, time: t, plain: plain) }
        }
        for f in 0..<frames {
            let t = move.seconds * Float(f) / Float(frames), st = move.state(body, at: Double(t))
            let (p, n) = skin(st)
            for (i, name) in ["left hand", "right hand", "left foot", "right foot"].enumerated() {
                note("\(name) can't reach", st.short[i], st.short[i] - 0.6, t, i < 2 ? "a hand can't reach what it holds or rests on" : "a foot can't reach where it stands")
            }
            for (i, name) in ["left elbow", "right elbow", "left knee", "right knee"].enumerated() {
                note("\(name) bent too far", st.flex[i], st.flex[i] - (i < 2 ? 156 : 152), t, i < 2 ? "an elbow folds too far" : "a knee folds too far")
            }
            for (i, name) in ["left hip", "right hip"].enumerated() {
                let h = hip(i, st), more: Float = slack > 0 ? 14 : 0
                note("\(name) folds too far", h.fold, h.fold - 138 - more, t, "a thigh folds further up to the belly than a hip can")
                note("\(name) bends back too far", h.back, h.back - 30 - more, t, "a leg goes further back than a hip can")
                note("\(name) spreads too far", h.out, h.out - 56 - more, t, "a leg goes further out to the side than a hip can")
            }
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
                note("\(q) through the floor", -low, -low - (q.isFoot ? 0.5 : (q.isHand ? 0.9 : 1.4)), t, "the \(q.plain) goes through the floor")
            }
            let place = gear.parts.map { $0(st) }
            var hold = Hold()
            for v in p where v.y < 1.3 { hold.touch(v) }
            for s in gear.solids {
                let m = place[s.part]
                // What a hand holds on to: something fixed, or something that stands on the floor itself.
                if s.material != .cable {
                    for g in st.grip where Self.distance(g, s, m) < 2.5 {
                        if fixed[s.part] { hold.held = true } else if gear.solids.contains(where: { $0.part == s.part && Self.lowest($0, m) < 1.5 }) { hold.touch(g) }
                    }
                }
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
                    note("\(q) into \(s.material)", -best, -best - Self.allowance(q, s.material), t, "the \(q.plain) goes into the \(s.material.plain)")
                    if best < 1.3 && (fixed[s.part] || s.material == .pad) {
                        for i in byPart[q.rawValue] where Self.distance(p[i], s, m) < 1.3 {
                            hold.touch(p[i])
                            if q.isLowerLeg && fixed[s.part], case .rod(let a, let b, _) = s.shape {
                                let e = m.point(a), f = m.point(b) - e, k = min(1, max(0, (p[i] - e).dot(f) / max(0.01, f.dot(f))))
                                if (e + f * k - p[i]).unit.y > 0.5 { hold.pinned = true }
                            }
                        }
                    }
                    if contacts && best < 3 { let k = "\(q)–\(s.material)#\(s.part)"; let o = near[k] ?? (.infinity, -.infinity); near[k] = (min(o.0, best), max(o.1, best)) }
                }
            }
            var middle = Vec()
            for q in Part.allCases {
                var sum = Vec()
                for i in byPart[q.rawValue] { sum += p[i] }
                middle += sum * (Self.weight[q.rawValue] / Float(max(1, byPart[q.rawValue].count)))
            }
            steady.append((hold.held || hold.touches, hold.held || hold.pinned ? -1 : hold.outside(middle)))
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
                for q in Part.allCases where !q.isHand {
                    let d = deep[q.rawValue]
                    note("\(s.material) through \(q)", d, d - Self.allowance(q, s.material), t, "the \(s.material.plain) goes through the \(q.plain)")
                }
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
                    note("\(a) inside \(b)", deep, deep - ok, t, "the \(a.plain) goes through the \(b.plain)")
                }
            }
        }
        // Whether anything carries the body. A stride or a jump leaves the ground for a moment; nobody hangs in the air.
        let each = move.seconds / Float(frames), pulled = gear.solids.contains { $0.material == .cable }
        let air = Self.longest(steady.map { !$0.held }), tipping = Self.longest(steady.map { $0.held && $0.off > (pulled ? 45 : 16) })
        /// How long a stretch lasts at the least, from its first look to its last: between two looks it may have ended.
        func lasts(_ stretch: (count: Int, from: Int)) -> Float { Float(max(0, stretch.count - 1)) * each }
        note("nothing carries the body (seconds)", lasts(air), slack + lasts(air) - 0.6, Float(air.from) * each,
             "the body floats in the air: the feet, knees, hands, back or seat have to rest on the floor, a bench or a bar")
        note("out of balance (cm)", steady.map(\.off).max() ?? 0, slack + lasts(tipping) - 0.8, Float(tipping.from) * each,
             "the body would tip over: its middle has to stay above what it stands, kneels, sits or lies on")
        // Jumps: each bone's turn from picture to picture, compared with the moments around it.
        let dt = move.seconds / Float(fine), quick: Float = slack > 0 ? 1.2 : 1
        for b in 0..<Bone.count {
            var speed = [Float](repeating: 0, count: fine)
            for f in 0..<fine {
                let a = states[f].turn[b].unit, c = states[(f + 1) % fine].turn[b].unit
                speed[f] = 2 * deg(acos(min(1, abs((a.v * c.v).sum())))) / dt
            }
            for f in 0..<fine {
                let around = (speed[(f + fine - 2) % fine] + speed[(f + 2) % fine]) / 2
                if speed[f] > 900 * quick || speed[f] > around * 3 + 260 * quick {
                    note("bone \(b) jumps", speed[f], slack + 1, Float(f) * dt, "a limb jumps instead of moving smoothly (add a frame in between)")
                }
            }
        }
        let notes = near.sorted { $0.key < $1.key }.map { "\($0.key) \(String(format: "%.1f…%.1f", $0.value.0, $0.value.1))" }
        return (worst.values.sorted { $0.amount > $1.amount }, notes)
    }
}
