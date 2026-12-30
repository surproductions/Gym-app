import Foundation

extension FigMoves {
    // MARK: Building blocks

    /// From the hips to the middle between the shoulder joints, for a trunk that leans and bends.
    static func spine(_ lean: Float, _ bend: Float) -> Vec {
        let bones: [(Vec, Float)] = [(Vec(0, 9.03, -2.11), 0.27), (Vec(0, 6.01, 0.87), 0.26), (Vec(0, 5.79, -0.89), 0.25), (Vec(0, 13.64, -2.11), 0.22), (Vec(0, 10.73, 6.73), 0)]
        var p = Vec(), q = lean
        for (d, share) in bones { p += Quat(q, about: Vec(1, 0, 0)) * d; q += bend * share }
        return p
    }

    /// Fingertips by the temples, elbows wide.
    static func handsByHead(_ p: inout FigPose) {
        p.arms.mode = .grip; p.arms.space = .head; p.arms.at = Vec(15.5, 4, -1.5); p.arms.axis = Vec(0.05, -0.65, -0.6); p.arms.toward = Vec(1, -0.35, 0.15); p.arms.wrist = -6; p.arms.fist = 0.38
    }
    /// Kneeling: the top of the foot on the floor, `z` under the ankle.
    static func kneel(_ l: inout FigLeg, x: Float, z: Float) { l.at = Vec(x, 14.6, z); l.tip = 180; l.toeOut = 0; l.knee = Vec(0, -1, 3) }

    static let matted = FigPose().with { $0.hips = Vec(0, 8.6, 0); $0.lean = -90; $0.chin = -13 }
    private static func handsOnFloor(_ p: inout FigPose) {
        p.arms.mode = .flat; p.arms.at = Vec(29, 0.9, 11); p.arms.axis = Vec(0.1, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(1, 0.1, 1); p.arms.fist = 0
    }

    // MARK: Hanging

    enum HangRaise { case knees, legs, toes }

    static func hangingRaise(_ kind: HangRaise) -> FigMove {
        let bar: Float = 226
        return FigMove.rep(out: kind == .toes ? 1.8 : 1.35, hold: 0.3, back: kind == .toes ? 2 : 1.7, rest: 0.35) { u in
            FigPose().with { p in
                // The legs come up first, then the hips curl under; the shoulders move back to keep the balance.
                let curl = ramp(u, 0.25, 1), tuck: Float = kind == .toes ? 72 : (kind == .knees ? 34 : 26)
                p.lean = -tuck * curl - 3 * u; p.bend = (kind == .toes ? 34 : 18) * curl; p.chin = mix(-3, 6, u)
                p.hips = Vec(0, bar - 74.2 + (kind == .toes ? 11.6 : 2.6) * curl, (kind == .toes ? -28.6 : -8.9) * u) - spine(p.lean, p.bend)
                p.legs.mode = .angles; p.legs.out = 2; p.legs.turn = 2
                switch kind {
                case .knees: p.legs.hip = mix(4, 84, u); p.legs.bend = mix(16, 104, ramp(u, 0, 0.9)); p.legs.point = 18
                case .legs: p.legs.hip = mix(3, 64, u); p.legs.bend = 5; p.legs.point = 24
                case .toes: p.legs.hip = mix(3, 97, u); p.legs.bend = mix(4, 8, u); p.legs.point = mix(20, 34, u)
                }
                p.arms.mode = .grip; p.arms.at = Vec(28, bar, 0); p.arms.axis = Vec(-1, 0, 0); p.arms.toward = Vec(1, -0.2, 0.1); p.arms.wrist = 4; p.arms.shrug = mix(10, 2, u)
            }
        }
        .with { $0.pullUpBar(y: bar, z: 0) }
        .seen(-62, swing: 18)
    }

    /// On the forearm pads of a knee-raise stand.
    static let captainsChair: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.5, rest: 0.3) { u in
        FigPose().with { p in
            let curl = ramp(u, 0.35, 1)
            p.hips = Vec(0, 112, 2.6 * curl); p.lean = -2 - 12 * curl; p.bend = 13 * curl; p.chin = 4 * u
            p.legs.mode = .angles; p.legs.hip = mix(3, 88, u); p.legs.bend = mix(12, 98, ramp(u, 0, 0.9)); p.legs.out = 2; p.legs.point = 18; p.legs.turn = 2
            p.arms.mode = .grip; p.arms.at = Vec(26, 131.5, 37); p.arms.axis = Vec(0, 1, 0.1); p.arms.toward = Vec(0.4, -1, -0.5); p.arms.wrist = 4; p.arms.shrug = 5
        }
    }
    .with { armStand($0, y: 131.5, z: 37) }
    .seen(-52, swing: 18)

    /// A stand with pads for the forearms and one for the back. The hands hold its upright handles at this height.
    static func armStand(_ g: FigGear, y: Float, z: Float) {
        g.plainPad(Vec(0, y + 6.5, z - 49.6), Vec(30, 54, 7))
        for s in [Float(-1), 1] {
            g.plainPad(Vec(s * 26, y - 10.2, z - 24), Vec(12, 7, 34))
            g.with(.accent) { g.rod(Vec(s * 26, y - 9.5, z), Vec(s * 26, y + 6.5, z + 1.6), 1.6, sides: 18) }
            g.post(Vec(s * 26, y - 15.5, z - 25), Vec(5, 5, 54)); g.post(Vec(s * 30, (y - 11.5) / 2, z - 52), Vec(6, y - 11.5, 7)); g.post(Vec(s * 30, 2.4, z - 35), Vec(7, 4.8, 78))
        }
        g.post(Vec(0, y - 15.5, z - 54), Vec(64, 6, 6)); g.post(Vec(0, y + 16.5, z - 54), Vec(7, 66, 6)); g.post(Vec(0, 12, z - 53), Vec(60, 5, 6))
    }

    // MARK: Held on the hands

    enum SitHold { case both, one, tuck }

    static func lSit(_ kind: SitHold) -> FigMove {
        .hold(FigPose().with { p in
            p.hips = Vec(0, 41.1, -9); p.lean = 3; p.bend = 5; p.chin = 0
            p.legs.mode = .angles; p.legs.hip = 88; p.legs.bend = 3; p.legs.out = 1.5; p.legs.point = 32; p.legs.turn = 0
            if kind != .both { p.legR.hip = 126; p.legR.bend = 140; p.legR.point = -14; p.legR.out = 3 }
            if kind == .tuck { p.legL = p.legR }
            p.arms.mode = .grip; p.arms.at = Vec(25, 20, 0); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.4, 0, -1); p.arms.wrist = 10; p.arms.shrug = -7
        })
        .with { $0.dipBars(y: 20, apart: 25, from: -19, to: 19) }
        .seen(-58)
    }

    // MARK: On the back

    static let lyingLegRaise: FigMove = .rep(out: 1.3, hold: 0.25, back: 1.7, rest: 0.25) { u in
        matted.with { p in
            p.lean = -90 - 4 * u; p.bend = 4 * u; p.hips.y += 0.7 * u
            p.legs.mode = .angles; p.legs.hip = mix(4, 87, u); p.legs.bend = mix(2, 7, u); p.legs.out = 1; p.legs.point = 24; p.legs.turn = 2
            handsOnFloor(&p)
        }
    }
    .with { $0.floorMat(from: -86, to: 98) }
    .seen(-62, swing: 18, pitch: 12)

    static let reverseCrunch: FigMove = .rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.25) { u in
        matted.with { p in
            // The hips roll up off the floor toward the ribs; the shoulders stay down.
            p.lean = -90 - 36 * u; p.bend = 36 * u
            p.hips = Vec(0, 8.6, 0) + spine(-90, 0) - spine(p.lean, p.bend)
            p.legs.mode = .angles; p.legs.hip = mix(84, 100, u); p.legs.bend = mix(88, 104, u); p.legs.out = 2; p.legs.point = 14; p.legs.turn = 2
            handsOnFloor(&p)
        }
    }
    .with { $0.floorMat(from: -86, to: 50) }
    .seen(-62, swing: 18, pitch: 12)

    static let crunch: FigMove = .rep(out: 0.9, hold: 0.35, back: 1.2, rest: 0.25) { u in
        matted.with { p in
            p.bend = 35 * u; p.chin = mix(-12, 12, u)
            p.legs.at = Vec(13, 0.9, 35); p.legs.toeOut = 6; p.legs.knee = Vec(0.1, 0.9, 0)
            handsByHead(&p)
        }
    }
    .with { $0.floorMat(from: -88, to: 56) }
    .seen(-60, swing: 18, pitch: 12)

    static let deadBug: FigMove = .cycle(seconds: 5) { t in
        matted.with { p in
            // Opposite arm and leg reach away, first one side, then the other.
            let l = ramp(t, 0.04, 0.2) * (1 - ramp(t, 0.29, 0.46)), r = ramp(t, 0.54, 0.7) * (1 - ramp(t, 0.79, 0.96))
            p.legs.mode = .angles; p.legs.turn = 0; p.legs.out = 2
            p.legL.hip = mix(90, 14, l); p.legL.bend = mix(90, 8, l); p.legL.point = 10
            p.legR.hip = mix(90, 14, r); p.legR.bend = mix(90, 8, r); p.legR.point = 10
            p.arms.plane = 6; p.arms.elbow = 6; p.arms.fist = 0.3; p.arms.toward = Vec(-0.5, 1, 0.3); p.arms.wrist = 0
            p.armR.raise = mix(90, 168, l); p.armL.raise = mix(90, 168, r)
        }
    }
    .with { $0.floorMat(from: -118, to: 92, wide: 70) }
    .seen(-62, swing: 18, pitch: 14)

    static let hollowHold: FigMove = .hold(matted.with { p in
        p.lean = -97; p.bend = 27; p.chin = 8; p.hips.y = 9.4
        p.legs.mode = .angles; p.legs.hip = 30; p.legs.bend = 3; p.legs.out = 1; p.legs.point = 34; p.legs.turn = 2
        p.arms.raise = 164; p.arms.plane = 14; p.arms.elbow = 6; p.arms.toward = Vec(0, 0.2, -1); p.arms.fist = 0.25; p.arms.turn = 40; p.arms.wrist = 0
    })
    .with { $0.floorMat(from: -116, to: 96) }
    .seen(-68, swing: 18, pitch: 10)

    /// Lying on a bench with only the shoulders down, the straight body lowered like a lever.
    static let dragonFlag: FigMove = .rep(out: 2.4, hold: 0.25, back: 1.5, rest: 0.3) { u in
        lying.with { p in
            let up = mix(62, 7, u)
            p.lean = -90 - up; p.bend = 0.66 * up; p.chin = mix(33, 0, u)
            p.hips = Vec(0, 52, 0) + spine(-87, -7) - spine(p.lean, p.bend) + Vec(0, 0.7, 0)
            p.legs = FigLeg(); p.legs.mode = .angles; p.legs.hip = 3; p.legs.bend = 3; p.legs.out = -1; p.legs.point = 34; p.legs.turn = 2
            p.arms.mode = .grip; p.arms.at = Vec(16.4, 40.6, -71); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.8, 0.4, 0.9); p.arms.wrist = 4
        }
    }
    .with { $0.flatBench(top: benchTop, from: -86, to: 34) }
    .seen(-62, swing: 16, pitch: 10)

    /// Feet locked under rollers on a bench that slopes down to the head.
    static let declineSitUp: FigMove = .rep(out: 1.5, hold: 0.25, back: 1.5, rest: 0.25) { u in
        FigPose().with { p in
            p.hips = Vec(0, 60 + 0.56 * u, -4 - 0.21 * u); p.lean = mix(-110, -42, ramp(u, 0.12, 1)); p.bend = mix(0, 34, ramp(u, 0, 0.6)); p.chin = mix(-8, 8, u)
            p.legs.at = Vec(9, 36, 46); p.legs.tip = 16; p.legs.toeOut = 4; p.legs.knee = Vec(0.1, 1, 0)
            handsByHead(&p)
        }
    }
    .with(declineBoard)
    .seen(-60, swing: 18, pitch: 9)

    /// The bench for it: hips at (60, −4), 20° down toward the head.
    static func declineBoard(_ g: FigGear) {
        let slope: Float = 20, hips = Vec(0, 60, -4), tilt = Quat(-slope, about: Vec(1, 0, 0))
        let along = Vec(0, sin(rad(slope)), cos(rad(slope))), up = Vec(0, cos(rad(slope)), -sin(rad(slope)))
        g.plainPad(hips + along * -34 - up * 12.0, Vec(30, 7, 104), turn: tilt)
        g.post(hips + along * -32 - up * 18, Vec(8, 5, 96), turn: tilt)
        // One roller under the knees, one over the feet.
        let foot = Vec(0, 36, 46) + Quat(16, about: Vec(1, 0, 0)) * Vec(0, 18.6, 4.2)
        g.roller(Vec(0, 67.6, 25.2), half: 24, 4.4); g.roller(foot, half: 22, 4)
        g.strut(Vec(0, 46, 20), Vec(0, 67.6, 25.2), 5); g.strut(Vec(0, 67.6, 25.2), Vec(0, foot.y, foot.z), 4)
        g.post(Vec(0, 26, 20), Vec(8, 48, 8)); g.post(Vec(0, 2.4, 20), Vec(54, 4.8, 8)); g.post(Vec(0, 2.4, -34), Vec(8, 4.8, 112)); g.post(Vec(0, 10, -80), Vec(7, 18, 7)); g.post(Vec(0, 2.4, -88), Vec(48, 4.8, 8))
    }

    // MARK: Kneeling

    static let cableCrunch: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.4, rest: 0.25) { u in
        FigPose().with { p in
            // The hips stay put and the ribs roll down toward them; the hands stay beside the forehead.
            p.hips = Vec(0, 45.5, -16); p.lean = mix(18, 32, u); p.bend = mix(8, 62, u); p.chin = mix(0, 16, u)
            kneel(&p.legL, x: 11, z: -44); p.legR = p.legL
            p.arms.mode = .grip; p.arms.space = .head; p.arms.at = Vec(7.6, 22, 12.5); p.arms.axis = Vec(-0.2, 0.6, 1); p.arms.toward = Vec(0.8, -1, 0.3); p.arms.wrist = 2
        }
    }
    .with { g in
        let top = Vec(0, 196, 62)
        g.behind { g.tower(at: Vec(0, 0, 96), height: 212, arm: top, pulled: { st in max(0, 118 - (st.grip[0].y + st.grip[1].y) / 2) }) }
        g.floorMat(from: -66, to: 34)
        ropeBetween(g, from: top, 20)
    }
    .seen(-60, swing: 18)

    static let abWheel: FigMove = .rep(out: 1.7, hold: 0.25, back: 1.4, rest: 0.3) { u in
        FigPose().with { p in
            // The hips move forward with the wheel while the back stays a little rounded.
            let tilt = mix(6, 60, u), knee = Vec(0, 5.6, 0)
            p.hips = knee + Vec(0, cos(rad(tilt)), sin(rad(tilt))) * 42; p.lean = mix(46, 86, u); p.bend = mix(16, 4, u); p.chin = mix(-6, -12, u)
            kneel(&p.legL, x: 9.5, z: -44.2); p.legR = p.legL
            let s = p.hips + spine(p.lean, p.bend), drop = s.y - 9
            // On straight arms.
            let arm = mix(66, 70.6, u)
            onBar(&p, 11, Vec(0, 9, s.z + (arm * arm - min(61, drop) * min(61, drop)).squareRoot()), elbows: Vec(0.6, 0, -1), wrist: 4)
        }
    }
    .with { g in
        g.floorMat(from: -62, to: 16)
        g.moving(FigGear.bar) {
            g.with(.chrome) { g.rod(Vec(-17.5, 0, 0), Vec(17.5, 0, 0), 1.3, sides: 18) }
            for s in [Float(-1), 1] { g.with(.accent) { g.rod(Vec(s * 5.2, 0, 0), Vec(s * 17.5, 0, 0), 1.6, sides: 18) } }
            g.with(.rubber) { g.rod(Vec(-3.2, 0, 0), Vec(3.2, 0, 0), 9, sides: 44) }
            g.with(.hub) { g.rod(Vec(-3.7, 0, 0), Vec(3.7, 0, 0), 4, sides: 28) }
        }
    }
    .seen(-66, swing: 18, pitch: 9)

    // MARK: Planks

    /// The ankles of a body on its toes, `heel` being how far they are lifted.
    static func toes(_ heel: Float, y: Float = 0) -> Vec { Vec(0, y + 3.67, 0) + Quat(heel, about: Vec(1, 0, 0)) * Vec(0, 5.88, -13.68) }

    static let frontPlank: FigMove = {
        let ankle = toes(76), y: Float = 34.2
        let z = ankle.z + (130.9 * 130.9 - (y - ankle.y) * (y - ankle.y)).squareRoot()
        return FigMove.hold(FigPose().with { p in
            (p.hips, p.lean) = plank(shoulderY: y, shoulderZ: z, ankle: ankle)
            p.chin = -10; p.bend = 1
            p.legs.at = Vec(8, 0, -13.7); p.legs.toeOut = 0; p.legs.heel = 76; p.legs.knee = Vec(0, -1, 0)
            p.arms.mode = .grip; p.arms.at = Vec(14, 5.6, z + 35.5); p.arms.axis = Vec(-0.2, 1, 0); p.arms.toward = Vec(0.3, -1.1, 0.9); p.arms.wrist = 2
        })
        .with { $0.floorMat(from: -14, to: z + 46) }
        .seen(-66, swing: 18, pitch: 9)
    }()

    static let sidePlank: FigMove = .hold(FigPose().with { p in
        p.hips = Vec(0, 41.8, 0); p.tilt = 74.2; p.look = -8
        p.legs.mode = .angles; p.legs.hip = 0; p.legs.bend = 2; p.legs.turn = 0; p.legs.point = 4
        p.legL.out = -1; p.legR.out = -6.4
        p.armL.mode = .grip; p.armL.at = Vec(49, 5.2, 35.5); p.armL.axis = Vec(0, 1, 0); p.armL.toward = Vec(0.95, -0.33, -0.4); p.armL.wrist = 2
        handOnHip(&p.armR)
    })
    .with { g in g.with(.mat) { g.box(Vec(-8, 0.45, 8), Vec(168, 0.9, 74), round: 0.4) } }
    .seen(12, swing: 20, pitch: 9)

    static let shoulderTaps: FigMove = {
        let ankle = toes(74), y: Float = 58.6
        let z = ankle.z + (130.9 * 130.9 - (y - ankle.y) * (y - ankle.y)).squareRoot()
        return FigMove.cycle(seconds: 2.8) { t in
            FigPose().with { p in
                let l = ramp(t, 0.03, 0.2) * (1 - ramp(t, 0.28, 0.46)), r = ramp(t, 0.53, 0.7) * (1 - ramp(t, 0.78, 0.96))
                (p.hips, p.lean) = plank(shoulderY: y, shoulderZ: z, ankle: ankle)
                // The weight moves over the hand that stays.
                p.hips.x = 3.5 * (r - l); p.chin = -12; p.bend = 1
                p.legs.at = Vec(17, 0, -13.7); p.legs.toeOut = 0; p.legs.heel = 74; p.legs.knee = Vec(0, -1, 0)
                func tap(_ a: inout FigArm, _ k: Float) {
                    a.mode = .flat; a.fist = 0.12 * k; a.at = mix3(Vec(22, 0, z + 4), Vec(9, 26, z + 8), Vec(-10.5, 47.6, z + 5), k)
                    a.palm = Vec(-sin(.pi * k), -cos(.pi * k), 0); a.axis = mix(Vec(0.12, 0, 1), Vec(-1, 0.1, 0.35), k); a.toward = mix(Vec(0.75, -0.9, -0.6), Vec(1, -0.7, 0.8), k)
                }
                tap(&p.armL, l); tap(&p.armR, r)
            }
        }
        .seen(-48, swing: 20, pitch: 12)
    }()

    // MARK: Upside down

    /// Upside down on straight arms: `tilt` leans the feet away from the hands' side.
    private static func inverted(_ tilt: Float) -> FigPose {
        FigPose().with { p in
            p.lean = 180 - tilt; p.bend = 0; p.chin = -22
            p.hips = Vec(0, 66.1, 0) - spine(p.lean, 0)
            p.legs.mode = .angles; p.legs.hip = 1; p.legs.bend = 2; p.legs.out = -2; p.legs.point = 42; p.legs.turn = 2
            p.arms.mode = .flat; p.arms.at = Vec(21, 0, 0); p.arms.axis = Vec(0.12, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(1, 0, 0.4); p.arms.fist = 0; p.arms.shrug = 6
        }
    }

    static func handstand(wall: Bool, taps: Bool = false) -> FigMove {
        // Tapping needs room between the chest and the wall.
        let body = inverted(taps ? 10.5 : (wall ? 5 : 0))
        let move: FigMove
        if taps {
            move = .cycle(seconds: 3.6) { t in
                body.with { p in
                    let l = ramp(t, 0.03, 0.19) * (1 - ramp(t, 0.29, 0.46)), r = ramp(t, 0.53, 0.69) * (1 - ramp(t, 0.79, 0.96))
                    p.hips.x = 6 * (r - l); p.hips.y -= 1.2 * (l + r); p.tilt = 2.5 * (l - r)
                    func tap(_ a: inout FigArm, _ k: Float) {
                        // The hand hangs loose as it leaves the floor and lands flat on the other shoulder.
                        a.at = mix3(Vec(21, 0, 0), Vec(14, 30, -17), Vec(-15, 52, -9), k)
                        a.palm = mix3(Vec(0, -1, 0), Vec(-1, 0, 0), Vec(0, 0, 1), k); a.axis = mix3(Vec(0.12, 0, 1), Vec(-0.2, -1, 0), Vec(-1, 0.1, 0.1), k)
                        a.toward = mix(Vec(1, 0, 0.4), Vec(1, -0.7, 0.8), k); a.fist = 0.3 * sin(.pi * k)
                    }
                    tap(&p.armL, l); tap(&p.armR, r)
                }
            }
        } else {
            // Balancing: small corrections with the fingers.
            move = FigMove(seconds: 4) { t in
                let s = sin(2 * .pi * t / 4)
                return body.with { p in
                    guard !wall else { p.bend += 0.6 * s; return }
                    p.lean += 0.9 * s; p.hips.z += 0.9 * s; p.legs.hip += 1.6 * s
                }
            }
        }
        return move.with { g in if wall { g.behind { g.wall(z: taps ? -39.1 : -25.2, height: 222, wide: 130) } } }
            .seen(wall ? -70 : -58, swing: wall ? 16 : 20, pitch: 6)
    }

    /// Head down to a mat and back up, heels sliding along the wall.
    static let handstandPushUp: FigMove = .rep(out: 1.4, hold: 0.2, back: 1.2, rest: 0.4) { u in
        inverted(5).with { p in
            p.hips.y -= 18.1 * u; p.hips.z += 1.5 * u; p.chin = mix(-22, -8, u); p.arms.shrug = 6 - 6 * u; p.arms.at = Vec(26, 0, 0); p.arms.toward = Vec(1, 0, 0.9)
        }
    }
    .with { g in g.behind { g.wall(z: -25.2, height: 222, wide: 130) } }
    .seen(-66, swing: 16, pitch: 6)

    /// From one foot on the floor up into a handstand and back.
    static let kickUp: FigMove = FigMove.rep(out: 1.6, hold: 0.9, back: 1.6, rest: 0.5) { u in
        inverted(0).with { p in
            p.lean = mix(116, 180, u); p.bend = mix(31, 0, u); p.chin = mix(-30, -22, u)
            p.hips = Vec(0, mix(63.6, 66.1, u), mix(-5, 0, u)) - spine(p.lean, p.bend)
            // Each leg swings up around its hip; the back one goes first.
            func leg(_ l: inout FigLeg, _ from: Float, _ reach: Float, _ k: Float) {
                let a = rad(mix(from, 180, k)), r = mix(reach, 85.4, ramp(k, 0, 0.35)), hip = p.hips.y, z = p.hips.z
                let ankle = Vec(mix(10, 8, k), hip - cos(a) * r, z - sin(a) * r), tip = mix(0, 180, k) + mix(8, 38, k) * ramp(k, 0, 0.15)
                l = FigLeg(); l.toeOut = 0; l.tip = tip; l.at = ankle - Quat(tip, about: Vec(1, 0, 0)) * Vec(0, 9.55, 0); l.knee = Vec(0, 0, 0)
            }
            let k = ramp(u, 0.14, 1), off = ramp(k, 0, 0.22)
            leg(&p.legR, 52, 85.4, ramp(u, 0, 0.82)); leg(&p.legL, 24, 82, k)
            // The other foot pushes off the floor, up onto its toes, and follows.
            p.legL.at = mix(Vec(10, 0, -45), p.legL.at, off); p.legL.tip *= off; p.legL.heel = 40 * ramp(u, 0, 0.16) * (1 - off)
        }
    }
    .seen(-74, swing: 16, pitch: 7)

    /// Hips stacked over the hands with the feet up on a box.
    static let pikeHold: FigMove = .hold(FigPose().with { p in
        p.lean = 171; p.bend = 0; p.chin = -20; p.hips = Vec(0, 66.1, 0) - spine(171, 0)
        p.legs.at = Vec(8, 50, -84); p.legs.heel = 44; p.legs.toeOut = 0
        p.arms.mode = .flat; p.arms.at = Vec(22, 0, 1); p.arms.axis = Vec(0.05, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(1, 0, -0.4); p.arms.fist = 0; p.arms.shrug = 6
    })
    .with { $0.woodBox(Vec(0, 25, -82), Vec(56, 50, 46)) }
    .seen(-90, swing: 18, pitch: 8)

    // MARK: Standing

    static let pallofPress: FigMove = .rep(out: 1.0, hold: 0.7, back: 1.1, rest: 0.35) { u in
        stand.with { p in
            p.hips = Vec(0, 92.4, -4); p.legs.at = Vec(18, 0, -2.5); p.legs.toeOut = 12; p.lean = 4
            // Both hands on one handle, pressed straight out without letting the cable turn the body.
            let at = mix3(Vec(1.6, 122, 24), Vec(1.6, 125, 45), Vec(1.6, 126, 62.7), u)
            p.arms.mode = .grip; p.arms.axis = Vec(0, 1, 0.1); p.arms.toward = Vec(1, -0.9, -0.2); p.arms.wrist = 4
            p.armL.at = at + Vec(0, 4.7, 0); p.armR.at = at - Vec(0, 4.7, 0)
        }
    }
    .with { g in
        let from = Vec(92, 124, 24)
        g.behind { g.tower(at: Vec(116, 0, 24), height: 200, arm: from, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - from).length - 82) }, facing: Vec(-1, 0, 0)) }
        g.moving({ st in .along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2, up: Vec(0, 0, 1)) }) { g.with(.accent) { g.rod(Vec(-10.5, 0, 0), Vec(10.5, 0, 0), 1.5, sides: 18) } }
        for e in [Float(-10), 10] {
            g.moving({ st in
                let m = (st.grip[0] + st.grip[1]) / 2, d = (st.grip[0] - st.grip[1]).unit
                return .span(m + d * e, m + (from - m).unit * 15)
            }) { g.with(.cable) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.45, sides: 8) } }
        }
        g.cable(from: from, to: { st in let m = (st.grip[0] + st.grip[1]) / 2; return m + (from - m).unit * 15 })
    }
    .seen(-34, swing: 18)

    static let sideBend: FigMove = .rep(out: 1.2, hold: 0.25, back: 1.2, rest: 0.3) { u in
        stand.with { p in
            p.legs.at = Vec(13, 0, -2.5)
            // Down toward the weight, then up and a little past straight.
            p.side = mix(-25, 9, u); p.tilt = mix(-3, 1, u); p.hips.x = mix(3, -1, u)
            p.armR.raise = mix(23, 10, u); p.armR.plane = 88; p.armR.elbow = 5; p.armR.fist = 1; p.armR.wrist = 2
            handOnHip(&p.armL)
        }
    }
    .with { $0.dumbbells([1], size: 6.4, head: 7) }
    .seen(-14, swing: 20)
}
