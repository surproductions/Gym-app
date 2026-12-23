import Foundation

extension FigMoves {
    // MARK: Pull-ups

    enum PullStyle { case regular, chinUp, slow, slowChin, scapular, hang, assisted, assistedChin, weighted, weightedChin }

    static func pullUp(_ style: PullStyle = .regular) -> FigMove {
        let bar: Float = 226, under = [.chinUp, .slowChin, .assistedChin, .weightedChin].contains(style), wide: Float = under ? 19 : 33
        let helped = style == .assisted || style == .assistedChin, slow = style == .slow || style == .slowChin
        func body(_ u: Float) -> FigPose {
            FigPose().with { p in
                // From a dead hang on straight arms.
                let drop: Float = under ? 74.8 : 73.6
                let up: Float = under ? 60 : 58.6
                p.hips = Vec(0, bar - 45 - drop + up * u, mix3(-1, -17, -19, u))
                p.lean = mix3(0, -8, -9, u); p.bend = -5 * u; p.chin = mix3(-3, -16, -8, u)
                p.legs.mode = .angles; p.legs.hip = mix(4, 10, u); p.legs.bend = mix(24, 52, u); p.legs.out = 2; p.legs.point = 26; p.legs.turn = 2
                // Kneeling on the pad: the shins stay level.
                if helped { p.legs.hip = mix(14, 12, u); p.legs.bend = 90 + p.legs.hip - p.lean; p.legs.out = 5 }
                p.arms.mode = .grip; p.arms.at = Vec(wide, bar, 0); p.arms.axis = Vec(under ? 1 : -1, 0, 0)
                p.arms.toward = under ? mix(Vec(0.35, 0, 1), Vec(0.3, -1, 0.3), ramp(u, 0, 0.5)) : mix(Vec(1, -0.2, 0.1), Vec(0.7, -1, -0.1), ramp(u, 0, 0.6))
                p.arms.wrist = 4; p.arms.shrug = mix(12, 0, ramp(u, 0, 0.4))
            }
        }
        let move: FigMove
        switch style {
        case .hang:
            move = FigMove(seconds: 4) { t in
                let s = sin(2 * .pi * t / 4)
                return body(0).with { $0.lean += 1.6 * s; $0.hips.z += 2.2 * s; $0.legs.hip -= 1.5 * s }
            }
        case .scapular:
            // Straight arms: only the shoulder blades pull down and let go.
            move = .rep(out: 0.8, hold: 0.5, back: 0.9, rest: 0.35) { u in
                body(0).with { $0.hips.y += 4.8 * u - 0.6; $0.arms.shrug = mix(14, -8, u); $0.lean = -5 * u; $0.bend = -4 * u }
            }
        default: move = .rep(out: 1.3, hold: 0.3, back: slow ? 3.4 : 1.6, rest: 0.4, body)
        }
        return move.with { g in
            g.pullUpBar(y: bar, z: 0)
            if helped { kneePad(g, back: -62) }
            if style == .weighted || style == .weightedChin { beltPlate(g) }
        }
        .seen(helped ? -52 : (under ? -40 : -34))
    }

    static let invertedRow: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.2) { u in
        FigPose().with { p in
            // A straight body hanging from a low bar, heels on the floor, chest to the bar.
            let bar = Vec(0, 92, -30), ankle = Vec(0, mix(9.8, 12.6, u), 78)
            let sy = mix(29.8, 73.5, u), sz = ankle.z - (130.9 * 130.9 - (sy - ankle.y) * (sy - ankle.y)).squareRoot()
            let up = Vec(0, sy - ankle.y, sz - ankle.z).unit
            p.hips = ankle + up * 85.6; p.lean = deg(atan2(up.z, up.y)) - 3.2; p.chin = mix(6, -4, u); p.bend = 0
            p.legs.mode = .angles; p.legs.hip = -3.2; p.legs.bend = 1; p.legs.out = 3; p.legs.point = mix(-2, 10, u)
            onBar(&p, 30, bar, elbows: Vec(0.8, -1, -0.3), wrist: 4)
        }
    }
    .with { g in
        g.with(.chrome) { g.rod(Vec(-62, 92, -30), Vec(62, 92, -30), 1.45, sides: 20) }
        for s in [Float(-1), 1] { g.post(Vec(s * 60, 56, -30), Vec(6, 112, 6)); g.post(Vec(s * 60, 2.2, -30), Vec(6, 4.4, 60)) }
    }
    .seen(-54, swing: 20, pitch: 11)

    // MARK: Pulldown and rows

    static func latPulldown(oneArm: Bool = false, under: Bool = false) -> FigMove {
        let hips = Vec(0, 57, 0), top = Vec(0, 222, 17)
        return FigMove.rep(out: 1.2, hold: 0.35, back: 1.5, rest: 0.3) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = mix(-4, -17, u); p.bend = -3 * u; p.chin = mix(-8, 2, u)
                p.legs.at = Vec(15, 0, 38); p.legs.toeOut = 8
                if oneArm {
                    p.lean = mix(-2, -8, u); p.side = mix(4, -5, u); p.armR.straight = lock(u)
                    p.armR.mode = .grip; p.armR.at = mix3(Vec(13, 163.5, 17), Vec(20, 138, 16), Vec(23, 111, 12), u); p.armR.axis = Vec(mix(-0.7, -0.1, u), 0, 1); p.armR.toward = Vec(0.7, -1, -0.2); p.armR.wrist = 4; p.armR.shrug = 12 * (1 - u)
                    p.armL.mode = .flat; p.armL.space = .world; p.armL.at = Vec(17, 79.9, 26); p.armL.axis = Vec(-0.25, 0, 1); p.armL.palm = Vec(0, -1, 0); p.armL.fist = 0.42; p.armL.toward = Vec(1, -0.8, -0.6)
                } else {
                    onBar(&p, under ? 19 : 38, Vec(0, mix(under ? 165 : 161, 113.5, u), mix3(12, 14.5, under ? 11 : 9.5, u)), under: under,
                          elbows: under ? mix(Vec(0.35, -0.2, 1), Vec(0.3, -1, -0.2), u) : mix(Vec(1, -0.4, 0.2), Vec(0.8, -1, -0.25), u), wrist: 4)
                    p.arms.shrug = 12 * (1 - u); p.arms.straight = lock(u)
                }
            }
        }
        .with { g in
            // The seat, the pad over the thighs and the frame in front.
            g.plainPad(Vec(0, 43.6, 2), Vec(36, 7, 40)); g.post(Vec(0, 21, 4), Vec(9, 40, 9)); g.post(Vec(0, 2.5, 24), Vec(8, 5, 92)); g.post(Vec(0, 2.5, -8), Vec(52, 5, 8))
            g.roller(Vec(0, 72.3, 27), half: 24, 5.2)
            g.strut(Vec(0, 72.3, 27), Vec(0, 72.3, 62), 5)
            g.behind {
                g.post(Vec(0, 112, 64), Vec(9, 224, 9)); g.post(Vec(0, 224, 40), Vec(8, 7, 58)); g.post(Vec(0, 2.5, 66), Vec(64, 5, 9))
                for s in [Float(-1), 1] { g.with(.chrome) { g.rod(Vec(s * 9, 8, 78), Vec(s * 9, 216, 78), 0.9, sides: 12) } }
                for k in 0..<7 { g.with(.rubber) { g.box(Vec(0, 9 + Float(k) * 4.4, 78), Vec(28, 4, 10), round: 0.8) } }
                g.moving({ st in .move(Vec(0, max(0, 165 - (oneArm ? st.grip[1].y : (st.grip[0].y + st.grip[1].y) / 2)), 0)) }) { for k in 7..<11 { g.with(.rubber) { g.box(Vec(0, 9 + Float(k) * 4.4, 78), Vec(28, 4, 10), round: 0.8) } } }
                g.post(Vec(0, 222, 74), Vec(26, 6, 8))
            }
            g.pulley(top + Vec(0, 1, 4.2))
            if oneArm {
                g.handle(1)
                g.cable(from: top, to: { st in st.grip[1] + (top - st.grip[1]).unit * 9 })
                strap(g, 1, toward: top)
            } else {
                // The long bar with bent ends.
                g.moving(FigGear.bar) {
                    g.with(.chrome) { g.tube([Vec(-54, -7, 0), Vec(-42, -1.2, 0), Vec(-30, 0, 0), Vec(30, 0, 0), Vec(42, -1.2, 0), Vec(54, -7, 0)], 1.35, bend: 6) }
                    g.with(.hub) { g.rod(Vec(0, 0, 0), Vec(0, 5, 0), 1.1) }
                }
                g.cable(from: top, to: { st in (st.grip[0] + st.grip[1]) / 2 + Vec(0, 4.6, 0) })
            }
        }
        .seen(-128, swing: 20, pitch: 6)
    }

    /// The two straps of a hand grip, from its ends to where the cable starts.
    static func strap(_ g: FigGear, _ s: Int, toward end: Vec, length: Float = 9) {
        for e in [Float(-6), 6] {
            g.moving({ st in .span(st.grip[s] + st.gripAxis[s] * e, st.grip[s] + (end - st.grip[s]).unit * length) }) { g.with(.cable) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.45, sides: 8) } }
        }
    }

    static func bentRow(_ held: Held = .barbell) -> FigMove {
        let hips = Vec(0, 85, -21), lean: Float = 58
        return FigMove.rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.35) { u in
            stand.with { p in
                p.hips = hips; p.lean = lean - 3 * u; p.bend = 2; p.chin = -22
                p.legs.at = Vec(13, 0, -2.5); p.legs.toeOut = 10
                let s = shoulder(hips, lean), belly = trunk(hips, lean - 3 * u, up: 25, out: 16)
                if held == .barbell {
                    onBar(&p, 29, mix3(Vec(0, s.y - 61.5, s.z - 1), Vec(0, s.y - 36, s.z - 5), belly, u), elbows: Vec(0.75, -0.15, -1), wrist: 4)
                } else {
                    p.arms.mode = .grip; p.arms.at = mix3(Vec(25, s.y - 60.5, s.z), Vec(29, s.y - 34, s.z - 7), Vec(29.5, belly.y + 5, belly.z - 7), u); p.arms.axis = mix(Vec(-0.6, 0, 1), Vec(-0.15, 0.25, 1), u)
                    p.arms.toward = Vec(0.5, -0.1, -1); p.arms.wrist = 3
                }
                p.arms.reach = 6 * (1 - u) - 5 * u; p.arms.straight = lock(u)
            }
        }
        .with { g in if held == .barbell { g.barbell() } else { g.dumbbells() } }
        .seen(-46, swing: 16)
    }

    static let dumbbellRow: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.35) { u in
        FigPose().with { p in
            // Left knee and hand on the bench, right foot on the floor; the right elbow drives past the ribs.
            p.hips = Vec(0, 90.5, -30); p.lean = mix(70.5, 73, u); p.bend = 1; p.chin = -20; p.twist = mix(-3, 3, u)
            p.legL.at = Vec(13, 58.6, -78); p.legL.tip = 180; p.legL.toeOut = 0; p.legL.knee = Vec(0, -1, 3)
            p.legR.at = Vec(19, 0, -24); p.legR.toeOut = 10
            let s = shoulder(p.hips, p.lean)
            p.armL.mode = .flat; p.armL.at = Vec(18, 44, s.z + 2); p.armL.axis = Vec(0.1, 0, 1); p.armL.palm = Vec(0, -1, 0); p.armL.fist = 0; p.armL.toward = Vec(0.6, 0, -1)
            p.armR.mode = .grip; p.armR.at = mix3(Vec(22, s.y - 61.5, s.z - 1), Vec(26.5, s.y - 34, s.z - 7), Vec(27, s.y - 12.5, s.z - 23), u); p.armR.axis = Vec(-0.15, 0, 1); p.armR.toward = Vec(0.25, 0, -1); p.armR.wrist = 3; p.armR.reach = 8 * (1 - u) - 6 * u; p.armR.straight = lock(u)
        }
    }
    .with { g in
        g.dumbbells([1], size: 6.4, head: 7)
        // The bench, set to the left.
        let x: Float = 14
        g.plainPad(Vec(x, 40.6, -28), Vec(29, 6.8, 118)); g.post(Vec(x, 34.8, -28), Vec(7, 5, 100))
        for z in [Float(-70), 14] { g.post(Vec(x, 17, z), Vec(6, 35, 6)); g.post(Vec(x, 2.2, z), Vec(44, 4.4, 6)) }
    }
    .seen(-48, swing: 16, pitch: 10)

    static let seatedRow: FigMove = .rep(out: 1.1, hold: 0.35, back: 1.4, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 47, -24); p.lean = mix(15, -5, u); p.bend = mix(6, -2, u); p.chin = -5
            p.legs.at = Vec(14, 25.5, 60.5); p.legs.tip = -66; p.legs.toeOut = 6; p.legs.knee = Vec(0.35, 1, 0)
            p.arms.mode = .grip; p.arms.at = mix3(Vec(5, 82.5, 52), Vec(5.4, 80, 25), Vec(5.8, 78.5, 1), u); p.arms.axis = Vec(-0.14, 1, 0.12); p.arms.toward = mix(Vec(1, -0.75, -0.1), Vec(0.45, -0.4, -1), u); p.arms.wrist = 4
            p.arms.reach = 9 * (1 - u) - 8 * u; p.arms.straight = lock(u)
        }
    }
    .with { g in
        let from = Vec(0, 80, 100)
        g.plainPad(Vec(0, 34.4, -30), Vec(34, 7, 52)); g.post(Vec(0, 15.5, -36), Vec(8, 31, 8)); g.post(Vec(0, 2.5, -36), Vec(50, 5, 8)); g.post(Vec(0, 27, 20), Vec(8, 6, 104)); g.post(Vec(0, 2.5, 74), Vec(56, 5, 8)); g.post(Vec(0, 14, 72), Vec(8, 24, 8))
        // Foot plates, flat against the soles.
        for s in [Float(-1), 1] { g.with(.frame) { g.box(Vec(s * 14.5, 32, 65.5), Vec(18, 34, 2.6), round: 1, turn: Quat(24, about: Vec(1, 0, 0))) } }
        g.post(Vec(0, 28, 69), Vec(40, 4, 6))
        g.behind { g.tower(at: Vec(0, 0, 116), height: 150, arm: from, pulled: { st in max(0, 50 - (st.grip[0].z + st.grip[1].z) / 2) }, facing: Vec(0, 0, -1)) }
        closeHandle(g)
        g.cable(from: from, to: { st in let m = (st.grip[0] + st.grip[1]) / 2; return m + (from - m).unit * 14 })
    }
    .seen(-66, swing: 18, pitch: 10)

    /// The V-shaped handle for both hands.
    static func closeHandle(_ g: FigGear) {
        let place: (FigState) -> Mat4 = { st in
            let m = (st.grip[0] + st.grip[1]) / 2, up = (st.gripAxis[0] + st.gripAxis[1]).unit, x = (st.grip[0] - st.grip[1]).across(up).unit
            return Mat4(x, up, x.cross(up), at: m)
        }
        g.moving(place) {
            g.with(.chrome) { for s in [Float(-1), 1] { g.tube([Vec(s * 5.4, -6.4, 0), Vec(s * 5.4, -7.6, 3), Vec(s * 1.2, 0, 14)], 0.9, bend: 2); g.tube([Vec(s * 5.4, 6.4, 0), Vec(s * 5.4, 7.6, 3), Vec(s * 1.2, 0, 14)], 0.9, bend: 2) } }
        }
        for s in 0..<2 { g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-6.4, 0, 0), Vec(6.4, 0, 0), 1.55, sides: 18) } } }
    }

    static let chestSupportedRow: FigMove = {
        let hips = Vec(0, 76, -23), lean: Float = 52
        let up = trunk(Vec(), lean, up: 1, out: 0), out = trunk(Vec(), lean, up: 0, out: 1)
        return FigMove.rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.35) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -3; p.chin = -18
                p.legs.at = Vec(15, 0, -52); p.legs.heel = 34; p.legs.toeOut = 6
                let s = shoulder(hips, lean)
                p.arms.mode = .grip; p.arms.at = mix3(Vec(24, s.y - 61, s.z - 1), Vec(29, s.y - 34, s.z - 7), Vec(31, s.y - 13, s.z - 19), u); p.arms.axis = mix(Vec(-0.5, 0, 1), Vec(-0.1, 0.3, 1), u); p.arms.toward = Vec(0.6, 0, -1); p.arms.wrist = 3
                p.arms.reach = 8 * (1 - u) - 7 * u; p.arms.straight = lock(u)
            }
        }
        .with { g in
            g.dumbbells()
            pronePad(g, hips, up, out, lean)
        }
        .seen(-46, swing: 18, pitch: 9)
    }()

    /// An incline bench to lie on face down.
    static func pronePad(_ g: FigGear, _ hips: Vec, _ up: Vec, _ out: Vec, _ lean: Float) {
        g.plainPad(hips + up * 32 + out * 18.6, Vec(27, 40, 6.8), turn: Quat(lean, about: Vec(1, 0, 0)))
        let low = hips + up * 2 + out * 25, high = hips + up * 34 + out * 24
        g.post(Vec(0, 2.2, low.z - 14), Vec(9, 4.4, 8)); g.post(Vec(0, 2.2, high.z + 14), Vec(46, 4.4, 6)); g.post(Vec(0, 4, (low.z + high.z) / 2), Vec(6, 5, high.z - low.z + 30))
        g.strut(Vec(0, 6, low.z - 8), low + up * 14, 5); g.strut(Vec(0, 6, high.z + 10), high - up * 6, 5)
    }

    static let rearDeltFly: FigMove = {
        let hips = Vec(0, 86, -23), lean: Float = 68
        return FigMove.rep(out: 1.1, hold: 0.3, back: 1.4) { u in
            stand.with { p in
                p.hips = hips; p.lean = lean; p.bend = 2; p.chin = -20
                p.legs.at = Vec(13, 0, -2.5); p.legs.toeOut = 10
                // Out to the sides like wings, elbows soft.
                p.arms.raise = 88; p.arms.plane = mix(6, 84, u); p.arms.elbow = 16; p.arms.toward = Vec(mix(-1, 0, u), 0, 1); p.arms.turn = mix(0, -8, u); p.arms.fist = 1; p.arms.wrist = 3
            }
        }
        .with { $0.dumbbells(size: 5, head: 5.6) }
        .seen(-34, swing: 20, pitch: 10)
    }()

    static let raiseY: FigMove = {
        let hips = Vec(0, 76, -23), lean: Float = 58
        let up = trunk(Vec(), lean, up: 1, out: 0), out = trunk(Vec(), lean, up: 0, out: 1)
        return FigMove.rep(out: 1.3, hold: 0.35, back: 1.4) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -4; p.chin = -16
                p.legs.at = Vec(15, 0, -54); p.legs.heel = 34; p.legs.toeOut = 6
                p.arms.raise = mix(64, 158, u); p.arms.plane = mix(12, 42, u); p.arms.elbow = 8; p.arms.turn = mix(-20, 10, u); p.arms.fist = 1; p.arms.wrist = 3
            }
        }
        .with { g in g.dumbbells(size: 4.4, head: 4.8); pronePad(g, hips, up, out, lean) }
        .seen(-42, swing: 18, pitch: 9)
    }()

    static let facePull: FigMove = .rep(out: 1.0, hold: 0.4, back: 1.3) { u in
        stand.with { p in
            p.hips = Vec(0, 94.4, -6); p.lean = mix(1, -5, u); p.chin = 1
            p.legL.at = Vec(12, 0, 7); p.legR.at = Vec(12, 0, -20); p.legR.heel = 8
            // From straight arms to hands beside the ears, elbows high and wide.
            p.arms.mode = .grip; p.arms.at = mix3(Vec(5.5, 150, 58), Vec(13, 153, 34), Vec(23, 157, 12), u); p.arms.axis = mix(Vec(-0.2, 0.9, -0.35), Vec(-0.25, 0.75, -0.6), u); p.arms.toward = Vec(1, 0.15, -0.55); p.arms.wrist = 4; p.arms.reach = 8 * (1 - u) - 6 * u; p.arms.straight = lock(u)
        }
    }
    .with { g in
        let from = Vec(0, 176, 100)
        g.behind { g.tower(at: Vec(0, 0, 118), height: 204, arm: from, pulled: { st in max(0, 60 - (st.grip[0].z + st.grip[1].z) / 2) }, facing: Vec(0, 0, -1)) }
        ropeBetween(g, from: from, 27)
    }
    .seen(-62, swing: 20)

    static let pullApart: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.2) { u in
        stand.with { p in
            p.legs.at = Vec(13, 0, -2.5)
            p.arms.raise = 88; p.arms.plane = mix(9, 79, u); p.arms.elbow = mix(8, 12, u); p.arms.toward = Vec(mix(-1, 0, u), 0, 1); p.arms.turn = mix(-88, -80, u); p.arms.fist = 1; p.arms.wrist = 0
            p.bend = -3 * u
        }
    }
    .with { g in
        // The band runs from the thumb side of one fist to the other's.
        g.band({ $0.grip[1] + $0.gripAxis[1] * 5.2 }, { $0.grip[0] + $0.gripAxis[0] * 5.2 })
        for s in 0..<2 { g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-5.4, 0, 0), Vec(5.4, 0, 0), 1.2, sides: 14) } } }
    }
    .seen(-28, swing: 22)
}
