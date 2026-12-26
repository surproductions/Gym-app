import Foundation

extension FigMoves {
    // MARK: Building blocks

    /// A point `r` from `c`, `a` degrees forward from straight down.
    static func arc(_ c: Vec, _ r: Float, _ a: Float) -> Vec { c + Vec(0, -cos(rad(a)), sin(rad(a))) * r }
    /// The way a palm faces when the forearm points `a` degrees forward from straight down, palm up.
    static func palmUp(_ a: Float) -> Vec { Vec(0, sin(rad(a)), cos(rad(a))) }

    static func handOnHip(_ a: inout FigArm) {
        a.mode = .grip; a.space = .pelvis; a.at = Vec(20.5, 11.5, 6); a.axis = Vec(-0.3, 0.35, 1); a.toward = Vec(1, 0, -0.5); a.wrist = 30; a.fist = 0.75
    }

    // MARK: Curls

    static func curl(_ held: Held = .dumbbells, hammer: Bool = false) -> FigMove {
        .rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.35) { u in
            stand.with { p in
                p.lean = -2 * u; p.legs.at = Vec(12, 0, -2.5)
                if held == .barbell {
                    // The elbows stay by the ribs while the bar swings up in an arc.
                    let a = mix(26, 134, u)
                    onBar(&p, 17.5, arc(Vec(0, 112.5, mix(3.2, 5, u)), 35, a), under: true, elbows: Vec(0.3, -0.2, -1), wrist: mix(4, -4, u))
                    p.arms.axis = Vec(0.9, 0, 0) + palmUp(a) * 0.42; p.arms.straight = lock(u)
                } else {
                    p.arms.raise = mix(9, 16, u); p.arms.plane = mix(80, 30, u); p.arms.elbow = mix(8, 134, u); p.arms.toward = Vec(-0.05, 0, 1)
                    // The palm turns up on the way (a hammer curl keeps the thumb on top).
                    p.arms.turn = hammer ? 4 : mix(4, 88, ramp(u, 0.05, 0.55)); p.arms.fist = 1; p.arms.wrist = 2
                }
            }
        }
        .with { g in if held == .barbell { g.curlBar() } else { g.dumbbells() } }
        .seen(-38, swing: 20)
    }

    /// A packed backpack held by its straps.
    static let backpackCurl: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.lean = -3 * u; p.legs.at = Vec(13, 0, -2.5)
            onBar(&p, 13.6, arc(Vec(0, 112.5, 5), 35, mix(33, 118, u)), under: true, elbows: Vec(0.35, -0.2, -1), wrist: mix(4, -4, u)); p.arms.straight = lock(u)
        }
    }
    .with { g in
        g.moving({ st in .move((st.grip[0] + st.grip[1]) / 2) }) {
            g.with(.pad) { g.box(Vec(0, -22, 1.5), Vec(20, 34, 12), round: 5); g.box(Vec(0, -27, 8.4), Vec(15, 18, 5), round: 2.4) }
            g.with(.accent) { g.box(Vec(0, -19.5, 11), Vec(12, 0.9, 0.8), round: 0.3) }
            g.with(.belt) { for s in [Float(-1), 1] { g.tube([Vec(s * 7, -7, 0), Vec(s * 7.6, 0, 0), Vec(s * 19.6, 0, 0), Vec(s * 18.6, -9, 0), Vec(s * 9, -20, 0)], 1.2, bend: 3) } }
        }
    }
    .seen(-38, swing: 20)

    static let cableCurl: FigMove = .rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.hips.z = -4; p.lean = -3; p.legs.at = Vec(12, 0, -6.5)
            onBar(&p, 18, arc(Vec(0, 112.5, 0), 35, mix(28, 132, u)), under: true, elbows: Vec(0.3, -0.2, -1), wrist: mix(4, -4, u)); p.arms.straight = lock(u)
        }
    }
    .with { g in
        let low = Vec(0, 16, 62)
        g.behind { g.tower(at: Vec(0, 0, 92), height: 200, arm: low, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - low).length - 70) }) }
        g.shortBar()
        g.cable(from: low, to: { st in (st.grip[0] + st.grip[1]) / 2 })
    }
    .seen(-52, swing: 18)

    /// Upper arms resting on a sloped pad.
    static func preacherCurl(_ held: Held = .barbell) -> FigMove {
        let hips = Vec(0, 55, -26), lean: Float = 15, lift: Float = 47
        return FigMove.rep(out: 1.0, hold: 0.3, back: 1.5, rest: 0.3) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = 7; p.chin = mix(2, 8, u)
                p.legs.at = Vec(20, 0, 8); p.legs.toeOut = 14
                p.arms.raise = lift + lean; p.arms.plane = 0; p.arms.elbow = mix(16, 126, u); p.arms.toward = Vec(0, 0.3, 1); p.arms.turn = held == .barbell ? 66 : 88; p.arms.fist = 1; p.arms.wrist = mix(2, -4, u); p.arms.reach = 9
            }
        }
        .with { g in
            // The pad lies under the upper arms.
            let s = shoulder(hips, lean) + Vec(0, 2, 7), d = Vec(0, -cos(rad(lift)), sin(rad(lift))), n = Vec(0, sin(rad(lift)), cos(rad(lift)))
            let mid = s * Vec(0, 1, 1) + d * 26.5 - n * 11
            g.plainPad(mid, Vec(60, 7, 25), turn: Quat(90 - lift, about: Vec(1, 0, 0)))
            g.post(Vec(0, mid.y / 2 - 1, mid.z - 2), Vec(8, mid.y - 6, 8)); g.post(Vec(0, 2.4, mid.z - 2), Vec(28, 4.8, 8))
            g.post(Vec(0, 2.4, (mid.z + hips.z) / 2), Vec(8, 4.8, mid.z - hips.z + 10)); g.post(Vec(0, 2.4, hips.z - 2), Vec(44, 4.8, 8))
            g.post(Vec(0, 21, hips.z - 2), Vec(8, 38, 8)); g.plainPad(Vec(0, hips.y - 11.9, hips.z - 1), Vec(34, 7, 27))
            if held == .barbell { g.curlBar() } else { g.dumbbells() }
        }
        .seen(-60, swing: 18)
    }

    /// Lying face down on a sloped bench, arms hanging straight down.
    static let spiderCurl: FigMove = {
        let hips = Vec(0, 76, -23), lean: Float = 52
        let up = trunk(Vec(), lean, up: 1, out: 0), out = trunk(Vec(), lean, up: 0, out: 1)
        return FigMove.rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.3) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -2; p.chin = -8
                p.legs.at = Vec(15, 0, -52); p.legs.heel = 34; p.legs.toeOut = 6
                let s = shoulder(hips, lean), a = mix(10, 128, u)
                p.arms.mode = .grip; p.arms.at = arc(Vec(23, s.y - 28.5, s.z + 2), 35, a); p.arms.axis = Vec(1, 0, 0) + palmUp(a) * 0.12; p.arms.toward = Vec(0.2, -0.8, -0.6); p.arms.wrist = mix(4, -4, u)
            }
        }
        .with { g in g.dumbbells(); pronePad(g, hips, up, out, lean) }
        .seen(-50, swing: 18, pitch: 9)
    }()

    static let inclineCurl: FigMove = {
        let hips = Vec(0, 55, 0), lean: Float = -38
        return FigMove.rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.35) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -2; p.chin = 8
                p.legs.at = Vec(18, 0, 40); p.legs.toeOut = 12; p.legs.knee = Vec(0.2, 0.4, 0)
                // The upper arms hang straight down behind the body the whole time.
                let s = shoulder(hips, lean), a = mix(4, 128, u)
                p.arms.mode = .grip; p.arms.at = arc(Vec(26 + 10.4 * sin(.pi * min(1, u * 0.8)), s.y - 28.5, s.z - 3), 35, a); p.arms.axis = Vec(1, 0, 0) + palmUp(a) * 0.12; p.arms.toward = Vec(0.25, 0.6, -0.8); p.arms.wrist = mix(4, -4, u)
            }
        }
        .with { g in
            g.dumbbells()
            g.inclineBench(angle: 90 + lean, hinge: hips - trunk(Vec(), lean, up: 8, out: 7.9), back: 82, seat: 36, seatTilt: 6)
        }
        .seen(-56, swing: 18)
    }()

    /// One arm behind the body with the cable coming from behind.
    static let bayesianCurl: FigMove = .rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.hips = Vec(0, 93.6, 2); p.lean = 8; p.chin = -4
            p.legL.at = Vec(11, 0, 18); p.legR.at = Vec(12, 0, -20); p.legR.heel = 12; p.legR.toeOut = 12
            p.armR.raise = 29; p.armR.plane = 152; p.armR.elbow = mix(8, 128, u); p.armR.toward = Vec(0, 0, 1); p.armR.turn = 86; p.armR.fist = 1; p.armR.wrist = 2
            handOnHip(&p.armL)
        }
    }
    .with { g in
        let low = Vec(-25, 34, -78)
        g.behind { g.tower(at: Vec(-25, 0, -100), height: 190, arm: low, pulled: { st in max(0, (st.grip[1] - low).length - 58) }, facing: Vec(0, 0, 1)) }
        g.handle(1); strap(g, 1, toward: low)
        g.cable(from: low, to: { st in st.grip[1] + (low - st.grip[1]).unit * 9 })
    }
    .seen(-64, swing: 18)

    // MARK: Triceps

    static let pushdown: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.3) { u in
        stand.with { p in
            p.hips = Vec(0, 94.2, -7); p.lean = 10; p.chin = 2; p.legs.at = Vec(12, 0, -3); p.legs.knee = Vec(0, 0, 0)
            // The elbows stay by the ribs; only the forearms move, and the rope parts at the bottom.
            let a = mix(106, 20, u)
            p.arms.mode = .grip; p.arms.at = arc(Vec(mix(6, 18, ramp(u, 0.35, 1)), 111, 4), 35, a); p.arms.axis = palmUp(a) + Vec(mix(-0.1, 0.25, u), 0, 0); p.arms.toward = Vec(0.4, -0.35, -1); p.arms.wrist = 2; p.arms.straight = lock(1 - u)
        }
    }
    .with { g in
        let top = Vec(0, 202, 46)
        g.behind { g.tower(at: Vec(0, 0, 82), height: 216, arm: top, pulled: { st in max(0, 130 - (st.grip[0].y + st.grip[1].y) / 2) }) }
        ropeBetween(g, from: top, 25)
    }
    .seen(-58, swing: 18)

    /// Overhead with one dumbbell in both hands, one in a single hand, or a rope from behind.
    static func overheadExtension(cable: Bool = false, oneArm: Bool = false) -> FigMove {
        if cable { return cableOverheadExtension }
        return FigMove.rep(out: 1.3, hold: 0.25, back: 1.1, rest: 0.4) { u in
            stand.with { p in
                p.legs.at = Vec(13, 0, -2.5); p.legs.toeOut = 12; p.lean = mix(-1, 1, u); p.bend = -3; p.chin = 4 * u
                if oneArm {
                    p.armR.raise = mix(172, 166, u); p.armR.plane = 60; p.armR.elbow = mix(10, 122, u); p.armR.toward = Vec(mix(0, -0.35, u), 0, -1); p.armR.turn = mix(-20, -40, u); p.armR.fist = 1; p.armR.wrist = 2
                    p.side = 3 * u; handOnHip(&p.armL)
                } else {
                    // The elbows stay by the ears; the forearms fold back and the weight hangs behind the head.
                    let a = mix(3, 118, u), e = Vec(6.3, 171.5, mix(4, 7, u))
                    p.arms.mode = .flat; p.arms.at = e + Vec(0, cos(rad(a)), -sin(rad(a))) * mix(33, 30, u); p.arms.palm = Vec(0, 1, mix(0.12, -0.34, u)); p.arms.axis = Vec(-0.16, mix(0, -0.1, u), -1)
                    p.arms.toward = Vec(0.75, 0.3, 1); p.arms.fist = 0.22; p.arms.shrug = 6; p.arms.straight = lock(u)
                }
            }
        }
        .with { g in
            if oneArm { g.dumbbells([1]) } else {
                g.uprightDumbbell { st in
                    let up = (st.gripPalm[0] + st.gripPalm[1]).unit
                    return .along(up, at: (st.rest[0] + st.rest[1]) / 2 - up * 6.9, up: Vec(1, 0, 0))
                }
            }
        }
        .seen(oneArm ? -58 : -62, swing: 18)
    }

    private static let cableOverheadExtension: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.3, rest: 0.35) { u in
        stand.with { p in
            p.hips = Vec(0, 93.4, 1); p.lean = 14; p.bend = -4; p.chin = -8
            p.legL.at = Vec(11, 0, 22); p.legR.at = Vec(12, 0, -24); p.legR.heel = 16; p.legR.toeOut = 10
            let a = mix(112, 10, u), e = Vec(mix(5.5, 10, u), 167, 22)
            p.arms.mode = .grip; p.arms.at = e + Vec(0, cos(rad(a)), -sin(rad(a))) * 35; p.arms.axis = Vec(-0.12, -sin(rad(a)), -cos(rad(a))); p.arms.toward = Vec(0.7, 0.4, 1); p.arms.wrist = 2; p.arms.shrug = 5; p.arms.straight = lock(1 - u)
        }
    }
    .with { g in
        let from = Vec(0, 142, -88)
        g.behind { g.tower(at: Vec(0, 0, -112), height: 204, arm: from, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - from).length - 74) }, facing: Vec(0, 0, 1)) }
        ropeBetween(g, from: from, 18)
    }
    .seen(-66, swing: 16)

    static let skullCrusher: FigMove = .rep(out: 1.3, hold: 0.25, back: 1.0, rest: 0.35) { u in
        lying.with { p in
            // The upper arms stay still, tipped a little toward the head.
            let a = mix(6, 108, u), e = Vec(0, 84.5, -51.5)
            onBar(&p, 17, e + Vec(0, cos(rad(a)), -sin(rad(a))) * 35, elbows: Vec(0.35, -0.5, 1), wrist: mix(6, 2, u))
            p.arms.axis = Vec(-0.9, 0, 0) + Vec(0, sin(rad(a)), cos(rad(a))) * -0.42; p.arms.straight = lock(u)
        }
    }
    .with { g in g.flatBench(top: benchTop, from: -82, to: 13); g.curlBar() }
    .seen(-56, swing: 18, pitch: 13)

    // MARK: Shoulders

    static func lateralRaise(cable: Bool = false) -> FigMove {
        if cable { return cableLateralRaise }
        return FigMove.rep(out: 1.1, hold: 0.3, back: 1.4, rest: 0.35) { u in
            stand.with { p in
                p.lean = 3; p.legs.at = Vec(12, 0, -3)
                p.arms.raise = mix(10, 86, u); p.arms.plane = mix(82, 78, u); p.arms.elbow = 15; p.arms.toward = Vec(0, 0, 1); p.arms.turn = -6 * u; p.arms.fist = 1; p.arms.wrist = 2
            }
        }
        .with { $0.dumbbells(size: 5, head: 5.6) }
        .seen(-26, swing: 22)
    }

    private static let cableLateralRaise: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.lean = 2; p.legs.at = Vec(12, 0, -3); p.side = -1 - 2 * u
            p.armR.raise = mix(17, 86, u); p.armR.plane = mix(8, 74, ramp(u, 0, 0.7)); p.armR.elbow = 14; p.armR.toward = Vec(mix(-0.6, 0, u), 0, 1); p.armR.turn = 0; p.armR.fist = 1; p.armR.wrist = 2
            handOnHip(&p.armL)
        }
    }
    .with { g in
        let low = Vec(66, 13, 34)
        g.behind { g.tower(at: Vec(96, 0, 34), height: 196, arm: low, pulled: { st in max(0, (st.grip[1] - low).length - 104) }, facing: Vec(-1, 0, 0)) }
        g.handle(1); strap(g, 1, toward: low)
        g.cable(from: low, to: { st in st.grip[1] + (low - st.grip[1]).unit * 9 })
    }
    .seen(-16, swing: 20)

    /// Holding a post and leaning away from it, which keeps the shoulder working at the bottom.
    static let leanAwayRaise: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.tilt = -15; p.hips = Vec(-2, 90.4, 0); p.side = 2
            p.legL.at = Vec(29, 0, -2.5); p.legR.at = Vec(-13, 0, -2.5)
            p.armL.mode = .grip; p.armL.space = .world; p.armL.at = Vec(49, 135, 4); p.armL.axis = Vec(0, 1, 0); p.armL.toward = Vec(0.2, -1, -0.4); p.armL.wrist = 4
            p.armR.raise = mix(4, 84, u); p.armR.plane = 80; p.armR.elbow = 14; p.armR.toward = Vec(0, 0, 1); p.armR.turn = 0; p.armR.fist = 1; p.armR.wrist = 2
        }
    }
    .with { g in
        g.dumbbells([1])
        g.with(.chrome) { g.rod(Vec(49, 0, 4), Vec(49, 190, 4), 1.6, sides: 20) }
        g.behind { g.post(Vec(49, 95, 4) + Vec(9, 0, 0), Vec(6, 190, 8)) }
        for y in [Float(20), 186] { g.post(Vec(53, y, 4), Vec(10, 5, 6)) }
        g.post(Vec(56, 2.2, 4), Vec(8, 4.4, 60))
    }
    .seen(-14, swing: 20)

    static let machineLateralRaise: FigMove = .rep(out: 1.1, hold: 0.35, back: 1.4, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 57, -10); p.lean = -5; p.chin = 3
            p.legs.at = Vec(18, 0, 30); p.legs.toeOut = 10
            p.arms.raise = mix(17, 86, u); p.arms.plane = 84; p.arms.elbow = 88; p.arms.toward = Vec(0, 0, 1); p.arms.turn = 0; p.arms.fist = 1; p.arms.wrist = 2
        }
    }
    .with { g in
        seat(g, hips: Vec(0, 57, -10), lean: -5)
        for s in 0..<2 {
            let f: Float = s == 0 ? 1 : -1, b = Bone.side(s), hub = Vec(20.8 * f, 102, -30)
            // The lever turns with the upper arm, its pad outside the elbow.
            let arm: (FigState) -> Mat4 = { st in
                let a = st.joint[b + Bone.upperArm1], e = st.joint[b + Bone.foreArm1], x = (e - a).unit
                let z = (st.joint[b + Bone.hand] - e).across(x).unit
                return Mat4(x, z.cross(x), z, at: e)
            }
            g.moving(arm) {
                g.with(.pad) { g.rod(Vec(-4, 8.6 * f, 1), Vec(-4, 8.6 * f, 20), 4.6, sides: 24) }
                g.with(.accent) { g.rod(Vec(-1, -2, 30) * Vec(1, 0, 1), Vec(-1, 0, 32), 1.2) }
                g.rod(Vec(-4, 8.6 * f, -20), Vec(-4, 8.6 * f, 1), 1.6)
            }
            g.moving({ st in let m = arm(st); return .span(hub, m.point(Vec(-4, 8.6 * f, -20))) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 2, sides: 16) }
            g.with(.hub) { g.rod(hub - Vec(0, 0, 4), hub + Vec(0, 0, 3), 4.6, sides: 26) }
        }
        g.post(Vec(0, 102, -36), Vec(52, 6, 6)); g.post(Vec(0, 52, -36), Vec(8, 100, 7))
    }
    .seen(-24, swing: 20)

    static let uprightRow: FigMove = .rep(out: 1.0, hold: 0.3, back: 1.3, rest: 0.35) { u in
        stand.with { p in
            p.legs.at = Vec(12, 0, -2.5)
            // The bar slides up the body, led by the elbows.
            onBar(&p, 23, Vec(0, mix(79.5, 119, u), mix3(17.5, 18.5, 21, u)), elbows: mix(Vec(1, 0, -0.3), Vec(1, 0.6, 0.1), u), wrist: mix(4, -8, u)); p.arms.straight = lock(u)
        }
    }
    .with { $0.barbell(plate: 15) }
    .seen(-34, swing: 20)

    // MARK: Chest machines and cables

    /// Two cables from the sides; `low` brings the hands up from the hips instead of down from the shoulders.
    static func cableFly(low: Bool = false) -> FigMove {
        .rep(out: 1.3, hold: 0.35, back: 1.5, rest: 0.3) { u in
            stand.with { p in
                p.hips = Vec(0, 93.4, low ? 2 : -2); p.lean = low ? 4 : 13; p.chin = low ? 0 : -8
                p.legL.at = Vec(11, 0, 18); p.legR.at = Vec(12, 0, -24); p.legR.heel = 14; p.legR.toeOut = 10
                // A wide arc around the shoulders, elbows softly bent, as if hugging a barrel. The palms face the way the hands move.
                p.arms.mode = .grip; p.arms.wrist = 4
                if low {
                    let from = mix(Vec(20.8, 139, 6.3), Vec(20.9, 140.6, 11.6), u), way = mix3(Vec(0.576, -0.813, -0.07), Vec(0.45, -0.49, 0.75), Vec(-0.24, 0.02, 0.97), u).unit
                    p.arms.at = from + way * 61.9
                    p.arms.axis = mix3(Vec(0.82, 0.55, -0.05), Vec(0.8, 0.36, -0.22), Vec(0.76, 0.57, 0.18), u); p.arms.toward = mix(Vec(0.4, -0.4, -1), Vec(1, -0.9, -0.2), u)
                } else {
                    let from = mix(Vec(21, 141, 9), Vec(20.9, 137, 13), u), way = mix3(Vec(0.96, 0.23, -0.15), Vec(0.62, -0.38, 0.69), Vec(-0.237, -0.582, 0.778), u).unit
                    p.arms.at = from + way * 61.9
                    p.arms.axis = mix(Vec(-0.1, 0.75, 0.6), Vec(-0.2, 0.77, 0.6), u); p.arms.toward = mix(Vec(0.3, -0.4, -1), Vec(1, -0.6, -0.35), u)
                }
            }
        }
        .with { g in
            for s in 0..<2 {
                let f: Float = s == 0 ? 1 : -1, from = Vec(f * 104, low ? 24 : 196, -14)
                g.behind { g.tower(at: Vec(f * 122, 0, -14), height: 212, arm: from, pulled: { st in max(0, (st.grip[s] - from).length - (low ? 78 : 58)) }, facing: Vec(-f, 0, 0)) }
                g.handle(s); strap(g, s, toward: from)
                g.cable(from: from, to: { st in st.grip[s] + (from - st.grip[s]).unit * 9 })
            }
        }
        .seen(-30, swing: 20)
    }

    /// The seated fly machine; `reverse` faces the pad and opens backward for the rear shoulders.
    static func pecDeck(reverse: Bool = false) -> FigMove {
        let hips = Vec(0, 57, reverse ? -16 : -10), lean: Float = reverse ? 5 : -5
        return FigMove.rep(out: 1.2, hold: 0.35, back: 1.4, rest: 0.3) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.chin = reverse ? -4 : 3
                p.legs.at = Vec(reverse ? 26 : 18, 0, reverse ? 9 : 30); p.legs.toeOut = reverse ? 24 : 10
                p.arms.raise = 82; p.arms.plane = reverse ? mix(6, 88, u) : mix(88, 5, u); p.arms.elbow = reverse ? 14 : mix(26, 20, u)
                let open = reverse ? u : 1 - u
                p.arms.toward = Vec(mix(-1, 0, open), 0, 1); p.arms.turn = 88; p.arms.fist = 1; p.arms.wrist = 2
            }
        }
        .with { g in
            let s0 = shoulder(hips, lean), top = s0.y + 46
            if reverse {
                g.plainPad(hips + Vec(0, -13.2, 0), Vec(36, 7, 36))
                g.plainPad(Vec(0, 92, hips.z + 23.2), Vec(26, 44, 7), turn: Quat(lean, about: Vec(1, 0, 0)))
                g.post(Vec(0, 20, hips.z), Vec(9, 38, 9)); g.post(Vec(0, 2.5, hips.z + 14), Vec(9, 5, 74)); g.post(Vec(0, 2.5, hips.z - 18), Vec(50, 5, 8))
                g.behind { g.post(Vec(0, top / 2, hips.z + 44), Vec(10, top, 8)); g.post(Vec(0, top, (s0.z + hips.z + 44) / 2), Vec(9, 6, hips.z + 48 - s0.z)); g.post(Vec(0, 2.5, hips.z + 50), Vec(60, 5, 9)) }
                g.post(Vec(0, 90, hips.z + 34), Vec(7, 7, 18))
            } else {
                seat(g, hips: hips, lean: lean)
                g.behind { g.post(Vec(0, top / 2, -46), Vec(10, top, 8)); g.post(Vec(0, top, (s0.z - 46) / 2), Vec(9, 6, s0.z + 50)); g.post(Vec(0, 2.5, -48), Vec(60, 5, 9)) }
            }
            g.post(Vec(0, top, s0.z), Vec(46, 6, 9))
            for s in 0..<2 {
                let f: Float = s == 0 ? 1 : -1, hub = Vec(s0.x * f, top, s0.z)
                // The lever swings around a hinge above the shoulder and hangs down to the handle.
                let swing: (FigState) -> Mat4 = { st in
                    let d = (st.grip[s] - hub) * Vec(1, 0, 1)
                    return .along(d, at: hub)
                }
                let r: Float = 57
                g.moving(swing) {
                    g.with(.hub) { g.rod(Vec(0, -6, 0), Vec(0, 5, 0), 4.4, sides: 24) }
                    g.tube([Vec(0, 0, 0), Vec(r, 0, 0), Vec(r, -34, 0)], 2, bend: 8)
                }
                g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-7, 0, 0), Vec(7, 0, 0), 1.6, sides: 18) } }
                g.moving({ st in .span(swing(st).point(Vec(r, -33, 0)), st.grip[s] + st.gripAxis[s] * (st.gripAxis[s].y > 0 ? 6 : -6)) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 1.5, sides: 14) }
            }
        }
        .seen(reverse ? -138 : -32, swing: 20)
    }
}
