import Foundation

extension FigMoves {
    // MARK: Walking and running

    enum Carry { case none, two, one }

    /// Values at even steps around a cycle, joined smoothly.
    static func loop(_ v: [Float], _ t: Float) -> Float {
        let n = v.count, x = (t - t.rounded(.down)) * Float(n), i = Int(x) % n, f = x - x.rounded(.down)
        let a = v[(i + n - 1) % n], b = v[i], c = v[(i + 1) % n], d = v[(i + 2) % n]
        let m0 = (c - a) / 2, m1 = (d - b) / 2, f2 = f * f, f3 = f2 * f
        let p0 = b * (2 * f3 - 3 * f2 + 1), p1 = c * (3 * f2 - 2 * f3)
        return p0 + p1 + m0 * (f3 - 2 * f2 + f) + m1 * (f3 - f2)
    }

    /// One foot through a step, `t` from the moment it lands: on the ground it moves back with the floor, rolls up onto
    /// the toes, then swings through.
    private static func step(_ t0: Float, run: Bool, _ l: inout FigLeg) {
        let t = t0 - t0.rounded(.down)
        let speed: Float = run ? 196 : 124, ground: Float = run ? 0.36 : 0.62, land: Float = run ? 20 : 29
        let off = land - speed * ground
        l.toeOut = run ? 3 : 6; l.knee = Vec(0, 0.15, 0)
        // The heel keeps rising while the toes leave the floor: the leg swings on without a jerk.
        l.heel = run ? 56 * ramp(t, 0.15, 0.44) * (1 - ramp(t, 0.42, 0.68)) : 56 * ramp(t, 0.31, 0.68) * (1 - ramp(t, 0.66, 0.86))
        if t < ground {
            // Heel first, then flat, then up on the toes.
            let toesUp = (run ? 7 : 17) * (1 - ramp(t, 0, run ? 0.07 : 0.10))
            l.tip = -toesUp
            l.at = Vec(l.at.x, 6.4 * sin(rad(toesUp)), land - speed * t)
        } else {
            let s = (t - ground) / (1 - ground), s2 = s * s, s3 = s2 * s, m = -speed * (1 - ground)
            // Leaves and meets the floor at the floor's own speed.
            let z0 = off * (2 * s3 - 3 * s2 + 1), z1 = land * (3 * s2 - 2 * s3)
            l.at.z = z0 + z1 + m * (s3 - 2 * s2 + s) * (run ? 0.55 : 0.6) + m * (s3 - s2) * (run ? 0.5 : 0.35)
            if run {
                l.at.y = 43 * ramp(s, -0.02, 0.22) * sin(.pi * pow(s, 0.86)) * (1 - 0.35 * ramp(s, 0.5, 1)) + 6.4 * sin(rad(7)) * ramp(s, 0.8, 1)
                l.tip = 62 * ramp(s, 0, 0.3) * (1 - ramp(s, 0.32, 0.86)) - 7 * ramp(s, 0.8, 1)
            } else {
                l.at.y = 10 * ramp(s, -0.02, 0.3) * sin(.pi * pow(s, 0.72)) * (1 - 0.3 * s) + 6.4 * sin(rad(17)) * ramp(s, 0.6, 1)
                l.tip = 6 * ramp(s, 0.05, 0.35) * (1 - ramp(s, 0.3, 0.75)) - 17 * ramp(s, 0.6, 1)
            }
        }
    }

    /// Points an upper arm by how far forward and how far out it is lifted.
    static func aim(_ a: inout FigArm, forward: Float, out: Float) {
        let f = rad(forward), o = rad(out), d = Vec(sin(o), -cos(o) * cos(f), cos(o) * sin(f))
        a.raise = deg(acos(max(-1, min(1, -d.y)))); a.plane = deg(atan2(d.x, d.z))
    }

    static func gait(run: Bool, carry: Carry = .none) -> FigMove {
        .cycle(seconds: run ? 0.74 : 1.12) { t in
            FigPose().with { p in
                // t is 0 when the left heel lands. The body is highest over a straight leg when walking, and in the
                // air when running.
                let c = cos(2 * .pi * t), s2 = cos(4 * .pi * (t - (run ? 0.17 : 0.06)))
                p.hips = Vec((run ? 1.2 : 2.0) * sin(2 * .pi * (t - 0.06)), run ? 89.2 - 2.9 * s2 : 93.0 - 1.4 * s2, 0)
                p.lean = run ? 9 : (carry == .none ? 2.5 : 3.5); p.chin = run ? -6 : -1
                // Hips and shoulders turn against each other.
                p.turn = -(run ? 7 : 5) * c; p.twist = (run ? 17 : (carry == .none ? 11 : 5)) * c
                p.tilt = -(run ? 2.5 : 3) * sin(2 * .pi * (t - 0.03)); p.side = (run ? 3.0 : 3.4) * sin(2 * .pi * (t - 0.03))
                p.look = -(run ? 9 : 5) * c
                p.legL.at.x = run ? 5.5 : 7.5; p.legR.at.x = p.legL.at.x
                step(t, run: run, &p.legL); step(t + 0.5, run: run, &p.legR)
                // Each arm swings with the opposite leg.
                func swing(_ a: inout FigArm, _ k: Float) {
                    a.wrist = 2; a.turn = 6
                    if run {
                        aim(&a, forward: 2 + 36 * k, out: 13); a.elbow = 96 + 12 * k; a.fist = 0.72; a.toward = Vec(-0.14 - 0.2 * k, 0, 1)
                    } else {
                        aim(&a, forward: 3 + 19 * k, out: 10); a.elbow = 14 + 10 * max(0, k); a.fist = 0.5; a.toward = Vec(-0.06, 0, 1)
                    }
                }
                func hold(_ a: inout FigArm, _ k: Float) {
                    a.mode = .angles; a.fist = 1; a.raise = 12; a.plane = 88 - 22 * k; a.elbow = 6; a.wrist = 2; a.toward = Vec(0, 0, 1)
                }
                if carry == .none || carry == .one { swing(&p.armL, -c) } else { hold(&p.armL, -c) }
                if carry == .none { swing(&p.armR, c) } else { hold(&p.armR, c) }
                // One heavy side: the trunk stays tall against it.
                if carry == .one { p.side += 2.5; aim(&p.armL, forward: 2 - 12 * c, out: 20) }
            }
        }
        .with { g in
            if carry == .two { g.dumbbells(size: 6.4, head: 7) } else if carry == .one { g.dumbbells([1], size: 6.8, head: 7.6) }
            // Marks on the floor slide back at walking speed.
            let speed: Float = run ? 196 : 124, gap = speed / 4, ends: Float = 92
            for k in 0..<Int((ends * 2 / gap).rounded(.up)) {
                g.moving({ st in
                    let w = (Float(k) - st.phase * 4 + 400).truncatingRemainder(dividingBy: (ends * 2 / gap).rounded(.up))
                    let z = -ends + w * gap, show = ramp(ends - abs(z), 0, 26)
                    // At the ends a mark shrinks away. One that's gone waits out of sight: a tiny one would still be a dot.
                    var m = Mat4.move(Vec(0, show < 0.03 ? -9000 : 0.12, z)); m.x *= max(0.03, show); m.z *= max(0.03, show)
                    return m
                }) { g.with(.light) { g.mark(Vec(46, 0.24, 1.6)) } }
            }
        }
        .seen(run ? -62 : -56, swing: 22, pitch: 7)
    }

    // MARK: Holding

    /// Standing tall with a dumbbell in each hand.
    static let standingHold: FigMove = .hold(carrying).with { $0.dumbbells(size: 6.4, head: 7) }.seen(-34)

    /// Plates pinched between thumb and fingers.
    static let platePinch: FigMove = .hold(carrying.with { p in
        p.arms.raise = 13; p.arms.fist = 0.3; p.arms.wrist = 0; p.arms.turn = 0
    })
    .with { g in
        for s in 0..<2 {
            g.moving({ st in .along(st.gripPalm[s], at: st.grip[s] + st.gripPalm[s] * 0.6 + Vec(0, -13.5, 0)) }) { g.plate(Vec(), along: Vec(1, 0, 0), 15, 3.4) }
        }
    }
    .seen(-34)

    /// The six-sided bar you stand inside, with handles at the sides.
    static func trapBar(_ g: FigGear) {
        g.moving(FigGear.bar) {
            // A six-sided frame with a handle across each side and the sleeves at its tips.
            let x: Float = 29, tip: Float = 48
            g.with(.chrome) {
                g.tube([Vec(0, 0, 38), Vec(-17, 0, 38), Vec(-tip, 0, 0), Vec(-17, 0, -38), Vec(17, 0, -38), Vec(tip, 0, 0), Vec(17, 0, 38), Vec(0, 0, 38)], 1.5, bend: 4)
                for s in [Float(-1), 1] { g.rod(Vec(s * (tip - 3), 0, 0), Vec(s * 74, 0, 0), 2.3, sides: 20); g.rod(Vec(s * x, 0, -23), Vec(s * x, 0, 23), 1.45, sides: 18) }
            }
            for s in [Float(-1), 1] {
                g.plate(Vec(s * 64, 0, 0), along: Vec(s, 0, 0), 21, 4.6)
                g.with(.accent) { g.rod(Vec(s * 66.8, 0, 0), Vec(s * 69, 0, 0), 3.2, sides: 22) }
            }
        }
    }

    static let trapBarHold: FigMove = .hold(stand.with { p in
        p.hips = Vec(0, 95.2, 0); p.legs.at = Vec(11, 0, -2.5)
        p.arms.mode = .grip; p.arms.at = Vec(29, 77.5, 1); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.4, 0, -1); p.arms.wrist = 2; p.arms.straight = 1
    })
    .with(trapBar)
    .seen(-46, swing: 18, pitch: 11)

    static let trapBarDeadlift: FigMove = .rep(out: 1.4, hold: 0.35, back: 1.4, rest: 0.45) { u in
        stand.with { p in
            p.hips = mix3(Vec(0, 58, -22), Vec(0, 79, -20), Vec(0, 95.2, 0), u)
            p.lean = mix3(46, 42, 0, u); p.bend = 4 * (1 - u); p.chin = mix(-22, 0, u)
            p.legs.at = Vec(12, 0, -2.5); p.legs.toeOut = 10
            p.arms.mode = .grip; p.arms.at = mix3(Vec(29, 22, 5), Vec(29, 51, 4), Vec(29, 77.5, 1), u); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.5, 0, -1); p.arms.wrist = 2; p.arms.straight = 1
        }
    }
    .with(trapBar)
    .seen(-46, swing: 16, pitch: 10)

    // MARK: More machines

    /// Shoulders under the pads of a sled that slides on slanted rails.
    static let hackSquat: FigMove = {
        let slope: Float = 58, d = Vec(0, sin(rad(slope)), -cos(rad(slope))), n = Vec(0, cos(rad(slope)), sin(rad(slope)))
        let base = Vec(0, 50, -14)
        return FigMove.rep(out: 1.5, hold: 0.2, back: 1.2) { u in
            FigPose().with { p in
                p.hips = base + d * mix(41, 0, u); p.lean = slope - 90; p.bend = 0; p.chin = 4
                p.legs.at = Vec(16, 13.5, 27); p.legs.tip = -20; p.legs.toeOut = 12; p.legs.knee = Vec(0.2, 0, 0)
                p.arms.mode = .grip; p.arms.at = p.hips + d * 54 + n * 24; p.arms.at.x = 28; p.arms.axis = d * 0.36 - n * 0.93; p.arms.toward = Vec(0.3, -1, 0.3); p.arms.wrist = 8
            }
        }
        .with { g in
            let q = Quat(slope - 90, about: Vec(1, 0, 0))
            // The foot plate.
            g.with(.frame) { g.box(Vec(0, 13.5, 31) + Quat(-20, about: Vec(1, 0, 0)) * Vec(0, -0.7, 0), Vec(66, 3.4, 44), round: 1.2, turn: Quat(-20, about: Vec(1, 0, 0))) }
            g.post(Vec(0, 7, 44), Vec(54, 14, 7)); g.post(Vec(0, 3, 6), Vec(8, 6, 84)); g.post(Vec(0, 3, 48), Vec(66, 6, 8))
            for s in [Float(-1), 1] {
                let a = base - n * 24 - d * 44, b = base - n * 24 + d * 112
                g.strut(a + Vec(s * 27, 0, 0), b + Vec(s * 27, 0, 0), 5.5)
                g.behind { g.post(Vec(s * 27, b.y / 2, b.z), Vec(6, b.y, 7)); g.post(Vec(s * 27, 3, (b.z - 26) / 2), Vec(6, 6, -b.z + 20)) }
            }
            // The sled.
            g.moving({ st in .move(st.joint[0]) }) {
                g.plainPad(d * 24 - n * 12.2, Vec(38, 78, 7), turn: q)
                g.post(d * 34 - n * 18, Vec(58, 7, 6), turn: q); g.post(d * -4 - n * 18, Vec(58, 7, 6), turn: q)
                for s in [Float(-1), 1] {
                    g.with(.pad) { g.box(d * 58.6 + n * 2 + Vec(s * 15.5, 0, 0), Vec(12, 8, 24), round: 3, turn: q) }
                    g.strut(d * 58 - n * 17 + Vec(s * 15.5, 0, 0), d * 60 + n * 10 + Vec(s * 15.5, 0, 0), 4)
                    // A handle in front of each shoulder pad.
                    let grip = d * 54 + n * 24 + Vec(s * 28, 0, 0), k = d * 0.36 - n * 0.93
                    g.with(.accent) { g.rod(grip - k * 8, grip + k * 7.5, 1.5) }
                    g.strut(d * 58 + n * 6 + Vec(s * 20, 0, 0), grip + k * 8, 3)
                    let hub = d * 34 - n * 18 + Vec(s * 29, 0, 0)
                    g.with(.chrome) { g.rod(hub, hub + Vec(s * 16, 0, 0), 2.4) }
                    g.plate(hub + Vec(s * 6, 0, 0), along: Vec(s, 0, 0), 17, 4.4)
                }
            }
        }
        .seen(-58, swing: 16, pitch: 9)
    }()

    /// Sitting and pressing two handles down beside the hips.
    static let machineDip: FigMove = .rep(out: 1.1, hold: 0.35, back: 1.3, rest: 0.25) { u in
        FigPose().with { p in
            p.hips = Vec(0, 57, -10); p.lean = mix(4, 8, u); p.bend = 2; p.chin = 2
            p.legs.at = Vec(16, 0, 28); p.legs.toeOut = 10
            // The handles swing down around the joints of their levers.
            let a = rad(mix(18, -21, u)), d = Vec(0, sin(a), cos(a))
            p.arms.mode = .grip; p.arms.at = Vec(29, 56.5, -48) + d * 53; p.arms.axis = d; p.arms.toward = Vec(0.45, 0.2, -1); p.arms.wrist = 8; p.arms.shrug = 5 * (1 - u) - 4 * u
        }
    }
    .with { g in
        seat(g, hips: Vec(0, 57, -10), lean: 0)
        for s in 0..<2 {
            let f: Float = s == 0 ? 1 : -1, hub = Vec(35 * f, 56.5, -48)
            g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-7.5, 0, 0), Vec(7, 0, 0), 1.6, sides: 18) } }
            g.moving({ st in .span(hub, st.grip[s] - st.gripAxis[s] * 8 + Vec(6 * f, 0, 0)) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 2, sides: 16) }
            g.moving({ st in .move(st.grip[s] - st.gripAxis[s] * 8) }) { g.rod(Vec(-1.6 * f, 0, 0), Vec(7.6 * f, 0, 0), 1.9, sides: 16) }
            g.with(.hub) { g.rod(hub - Vec(4 * f, 0, 0), hub + Vec(4 * f, 0, 0), 5, sides: 26) }
            g.post(Vec(hub.x, 28.2, -52), Vec(6, 56.4, 7)); g.post(Vec(hub.x, 2.5, -34), Vec(6, 5, 60))
        }
        g.post(Vec(0, 30, -52), Vec(70, 6, 6))
    }
    .seen(-48, swing: 20)

    /// Sitting with the chest on a pad, pulling two handles to the ribs.
    static let machineRow: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.4, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 57, -20); p.lean = 6; p.bend = mix(1.5, -1, u); p.chin = -2
            p.legs.at = Vec(24, 0, 8); p.legs.toeOut = 20; p.legs.knee = Vec(0.4, 0, 0)
            p.arms.mode = .grip; p.arms.at = mix3(Vec(24, 95, 41), Vec(27, 89, 19), Vec(27, 86, -3), u); p.arms.axis = Vec(-0.25, 1, 0.15); p.arms.toward = mix(Vec(1, -0.75, -0.2), Vec(0.4, -0.3, -1), u); p.arms.wrist = 3; p.arms.reach = 9 * (1 - u) - 8 * u; p.arms.straight = lock(u)
        }
    }
    .with { g in
        g.plainPad(Vec(0, 43.8, -18), Vec(34, 7, 38)); g.post(Vec(0, 20, -20), Vec(9, 40, 9)); g.post(Vec(0, 2.5, -20), Vec(50, 5, 8)); g.post(Vec(0, 2.5, 16), Vec(9, 5, 80))
        g.plainPad(Vec(0, 95, 4.4), Vec(24, 30, 7), turn: Quat(6, about: Vec(1, 0, 0))); g.post(Vec(0, 92, 21), Vec(6, 6, 24)); g.post(Vec(0, 70, 34), Vec(9, 140, 8)); g.post(Vec(0, 2.5, 54), Vec(64, 5, 8)); g.post(Vec(0, 138, 34), Vec(68, 6, 6))
        for s in 0..<2 {
            // The levers hang from the top of the frame.
            let f: Float = s == 0 ? 1 : -1, hub = Vec(36 * f, 138, 34)
            g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-7, 0, 0), Vec(8, 0, 0), 1.6, sides: 18) } }
            g.moving({ st in .span(hub, st.grip[s] + st.gripAxis[s] * 8.5) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 2, sides: 16) }
            g.with(.hub) { g.rod(hub - Vec(4 * f, 0, 0), hub + Vec(4 * f, 0, 0), 5, sides: 26) }
        }
    }
    .seen(-58, swing: 18)

    /// Standing over a bar that turns on the floor behind, pulling its loaded end up to the ribs.
    static let tBarRow: FigMove = {
        let hips = Vec(0, 83, -23), lean: Float = 52, pivot = Vec(0, 7, -128)
        return FigMove.rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.35) { u in
            stand.with { p in
                p.hips = hips; p.lean = lean - 3 * u; p.bend = 2; p.chin = -20
                p.legs.at = Vec(21, 0, -2.5); p.legs.toeOut = 14
                let s = shoulder(hips, lean)
                p.arms.mode = .grip; p.arms.at = mix3(Vec(6.5, s.y - 59.5, s.z + 3), Vec(6.5, s.y - 42, s.z + 3), Vec(6.5, s.y - 27, s.z), u)
                p.arms.axis = Vec(-0.1, 0.25, 1); p.arms.toward = mix(Vec(1, 0.1, -0.8), Vec(0.7, 0, -1), u); p.arms.wrist = 3; p.arms.reach = 7 * (1 - u) - 6 * u; p.arms.straight = lock(u)
            }
        }
        .with { g in
            let bar: (FigState) -> Mat4 = { st in
                let m = (st.grip[0] + st.grip[1]) / 2 - Vec(0, 6.4, 0)
                return .along(m - pivot, at: m)
            }
            g.moving(bar) {
                g.with(.chrome) { g.rod(Vec(-160, 0, 0), Vec(12, 0, 0), 1.5, sides: 18); g.rod(Vec(12, 0, 0), Vec(42, 0, 0), 2.4, sides: 20) }
                g.with(.hub) { g.rod(Vec(11, 0, 0), Vec(12.6, 0, 0), 3.4, sides: 22) }
                g.plate(Vec(17, 0, 0), along: Vec(1, 0, 0), 17, 4.4); g.plate(Vec(22, 0, 0), along: Vec(1, 0, 0), 17, 4.4)
            }
            // The V handle hooked under the bar.
            for s in 0..<2 {
                g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-6.4, 0, 0), Vec(6.4, 0, 0), 1.55, sides: 18) } }
                for e in [Float(-6.4), 6.4] { g.moving({ st in .span(st.grip[s] + st.gripAxis[s] * e, bar(st).point(Vec(e, -2, 0))) }) { g.with(.chrome) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.9, sides: 12) } } }
            }
            g.behind { g.post(Vec(0, 2.5, pivot.z), Vec(34, 5, 34)); g.with(.hub) { g.rod(pivot - Vec(5, 0, 0), pivot + Vec(5, 0, 0), 4) } }
        }
        .seen(-52, swing: 18, pitch: 9)
    }()

    static let inclineMachinePress: FigMove = {
        let hips = Vec(0, 57, -8), lean: Float = -30
        let u0 = trunk(Vec(), lean, up: 1, out: 0), n0 = trunk(Vec(), lean, up: 0, out: 1)
        return FigMove.rep(out: 1.2, hold: 0.35, back: 1.3, rest: 0.25) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -2; p.chin = 8
                p.legs.at = Vec(19, 0, 34); p.legs.toeOut = 12
                let c = hips + u0 * 37
                p.arms.mode = .grip; p.arms.at = mix3(c + n0 * 18 + Vec(34, 0, 0), c + n0 * 36 + u0 * 7 + Vec(31, 0, 0), c + n0 * 52 + u0 * 14 + Vec(25, 0, 0), u)
                p.arms.axis = Vec(-1, 0.1, 0); p.arms.toward = Vec(1, -0.6, -0.5); p.arms.wrist = 6; p.arms.straight = lock(1 - u)
            }
        }
        .with { g in seat(g, hips: hips, lean: lean); leverMachine(g, pivot: Vec(43, 138, -62), top: true) }
        .seen(-52, swing: 20)
    }()

    /// Wide hands; the body shifts over one hand while the other arm stays straight, then to the other side.
    static let archerPushUp: FigMove = {
        FigMove.cycle(seconds: 4.4) { t in
            FigPose().with { p in
                let l = ramp(t, 0.04, 0.2) * (1 - ramp(t, 0.27, 0.44)), r = ramp(t, 0.54, 0.7) * (1 - ramp(t, 0.77, 0.94)), k = l + r
                let heel = mix(70, 86, k), ankle = toes(heel), y = mix(54, 27, k), z = ankle.z + (130.9 * 130.9 - (y - ankle.y) * (y - ankle.y)).squareRoot()
                (p.hips, p.lean) = plank(shoulderY: y, shoulderZ: z, ankle: ankle)
                p.hips.x = 10 * (l - r); p.hips.z -= 1.7 * k; p.turn = 6.5 * (l - r); p.chin = -14; p.bend = 1
                p.legs.at = Vec(14, 0, -13.7); p.legs.toeOut = 0; p.legs.heel = heel; p.legs.knee = Vec(0, -1, 0)
                p.arms.mode = .flat; p.arms.palm = Vec(0, -1, 0); p.arms.fist = 0; p.arms.at = Vec(45, 0, 121); p.arms.axis = Vec(1, 0, 1); p.arms.toward = Vec(0.35, -0.3, -1)
            }
        }
        .seen(-30, swing: 22, pitch: 15)
    }()

    // MARK: Help from a machine

    /// The kneeling pad of an assisted pull-up and dip machine: it rises with the knees.
    static func kneePad(_ g: FigGear, back: Float) {
        let knee: (FigState) -> Vec = { st in
            let k = (st.joint[Bone.side(0) + Bone.shin1] + st.joint[Bone.side(1) + Bone.shin1]) / 2
            return Vec(0, k.y, k.z)
        }
        g.moving({ st in .move(knee(st)) }) {
            g.plainPad(Vec(0, -7.7, -13), Vec(42, 7, 40)); g.post(Vec(0, -13.1, -15), Vec(36, 4, 34))
        }
        let hub = Vec(0, 34, back + 5)
        g.moving({ st in .span(hub, knee(st) + Vec(0, -15.1, -22)) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 2.6, sides: 18) }
        g.with(.hub) { g.rod(hub - Vec(6, 0, 0), hub + Vec(6, 0, 0), 5, sides: 26) }
        g.post(Vec(0, 26, back), Vec(8, 52, 8)); g.post(Vec(0, 2.4, back), Vec(64, 4.8, 8))
    }

    /// A weight plate on a chain from a dipping belt, resting against the front of the thighs.
    static func beltPlate(_ g: FigGear) {
        guard let b = FigureBody.current else { return }
        // Around the hips, a finger off the skin.
        let hips: [(Float, Float)] = [(0, 14.4), (18, 14.7), (38, 16.8), (58, 17.8), (80, 17.6), (100, 16.2), (120, 15.0), (140, 12.9), (160, 10.4), (180, 8.6)]
        var ring: [Vec] = []
        for (a, r) in hips { ring.append(Vec(sin(rad(a)) * r, 100, cos(rad(a)) * r)) }
        for (a, r) in hips.reversed() where a > 0 && a < 180 { ring.append(Vec(-sin(rad(a)) * r, 100, cos(rad(a)) * r)) }
        g.moving({ st in Mat4(st.turn[Bone.pelvis], at: st.joint[Bone.pelvis] - st.turn[Bone.pelvis] * b.joint[Bone.pelvis]) }) { g.with(.belt) { g.belt(ring, tall: 5) } }
        // The plate lies against whichever thigh is further forward.
        let low: (FigState) -> Vec = { st in
            let l = st.place(Vec(12, 66, 15.4), on: Bone.side(0) + Bone.thigh1, b), r = st.place(Vec(-12, 66, 15.4), on: Bone.side(1) + Bone.thigh1, b)
            return Vec((l.x + r.x) / 2, (l.y + r.y) / 2, max(l.z, r.z) + 3.4)
        }
        for s in [Float(-1), 1] {
            g.moving({ st in .span(st.place(Vec(s * 9.5, 99, 16.4), on: Bone.pelvis, b), low(st) + Vec(s * 0.8, 1.5, 2.2)) }) { g.with(.cable) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.6, sides: 8) } }
        }
        g.moving({ st in .move(low(st)) }) { g.plate(Vec(), along: Vec(0, 0, 1), 15, 4) }
    }
}
