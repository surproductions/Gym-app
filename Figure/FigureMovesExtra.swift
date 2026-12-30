import Foundation

// Exercises people add themselves that aren't in the app's own plans.

extension FigMoves {
    // MARK: Building blocks

    /// A foot in the air (or on its toes): where the ankle is, how far the whole foot is tipped toes down, and how far
    /// the heel is lifted over bent toes.
    static func foot(_ l: inout FigLeg, ankle: Vec, tip: Float, heel: Float = 0) {
        l.mode = .planted; l.tip = tip; l.heel = heel
        l.at = ankle - Quat(tip, about: Vec(1, 0, 0)) * (toes(heel) + Vec(0, 0, 13.68))
    }

    /// A hand somewhere with the elbow at a chosen spot (all on the arm's own side: x is outward).
    static func bent(_ a: inout FigArm, from s: Vec, elbow e: Vec, hand: Vec) {
        let d = (hand - s).unit, k = e - s
        a.mode = .grip; a.at = hand; a.toward = k - d * k.dot(d)
    }

    /// On hands and knees, the knees at z = 0.
    static let allFours: FigPose = FigPose().with { p in
        p.hips = Vec(0, 48.2, 0); p.lean = 74; p.bend = -2; p.chin = -16
        kneel(&p.legL, x: 10, z: -44.2); p.legR = p.legL
        let s = shoulder(p.hips, p.lean)
        p.arms.mode = .flat; p.arms.at = Vec(21, 0.9, s.z + 2); p.arms.axis = Vec(0.05, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(1, -0.4, -0.5); p.arms.fist = 0
    }

    /// Sitting on a bench whose top is at 44.
    private static let sitting: FigPose = FigPose().with { p in
        p.hips = Vec(0, 52.4, 0); p.legs.at = Vec(17, 0, 40); p.legs.toeOut = 10
    }

    // MARK: Shoulders and arms

    /// Both dumbbells up in front to shoulder height, palms down.
    static let frontRaise: FigMove = .rep(out: 1.1, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.lean = -3 * u; p.legs.at = Vec(13, 0, -2.5)
            p.arms.raise = mix(16, 90, u); p.arms.plane = mix(5, 2, u); p.arms.elbow = 9; p.arms.turn = -84; p.arms.toward = Vec(0, u, 1 - 0.8 * u); p.arms.fist = 1; p.arms.wrist = 2
        }
    }
    .with { $0.dumbbells(size: 5, head: 5.6) }
    .seen(-46, swing: 20)

    static func shrug(_ held: Held = .dumbbells) -> FigMove {
        .rep(out: 0.75, hold: 0.5, back: 0.95, rest: 0.3) { u in
            carrying.with { p in
                p.chin = -2 * u
                if held == .barbell {
                    onBar(&p, 27, Vec(0, mix(79.5, 84, u), 17.2), elbows: Vec(0.6, 0, -1), wrist: 3)
                    p.arms.shrug = mix(-2, 17, u); p.arms.straight = 1
                } else { p.arms.shrug = mix(-2, 17, u) }
            }
        }
        .with { g in if held == .barbell { g.barbell() } else { g.dumbbells(size: 6.4, head: 7) } }
        .seen(-30, swing: 20)
    }

    /// Bent over, the upper arms along the ribs; only the forearms swing back and up.
    static let kickback: FigMove = .rep(out: 0.9, hold: 0.4, back: 1.2, rest: 0.3) { u in
        stand.with { p in
            p.hips = Vec(0, 90.5, -21); p.lean = 62; p.bend = 2; p.chin = -16; p.legs.at = Vec(12, 0, -2.5)
            let s = shoulder(p.hips, p.lean), a = mix(6, -72, u)
            p.arms.mode = .grip; p.arms.at = arc(arc(Vec(25.5, s.y, s.z), 28, -70), 36, a); p.arms.axis = palmUp(a); p.arms.toward = Vec(0.2, -0.6, -0.8); p.arms.wrist = 2
        }
    }
    .with { $0.dumbbells(size: 5, head: 5.6) }
    .seen(-66, swing: 18)

    /// A curl with the palms facing down.
    static let reverseCurl: FigMove = .rep(out: 1.0, hold: 0.3, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.lean = -2 * u; p.legs.at = Vec(12, 0, -2.5)
            onBar(&p, 21, arc(Vec(0, 112.5, mix(3.4, 6, u)), 35, mix(27, 126, u)), elbows: Vec(0.45, -0.2, -1), wrist: mix(4, 10, u)); p.arms.straight = lock(u)
        }
    }
    .with { $0.barbell(plate: 13) }
    .seen(-38, swing: 20)

    /// Forearms on the thighs, palms up: only the wrists move.
    static let wristCurl: FigMove = .rep(out: 0.8, hold: 0.3, back: 1.0, rest: 0.25) { u in
        sitting.with { p in
            p.lean = 14; p.bend = 14; p.chin = 8; p.legs.at = Vec(16.5, 0, 40); p.legs.toeOut = 6
            let w = rad(mix(-32, 42, u)), wrist = Vec(17, 65, 46)
            bent(&p.arms, from: Vec(20.8, 93, 19), elbow: Vec(19.5, 65.5, 20), hand: wrist + Vec(0, sin(w), cos(w)) * 10.4)
            p.arms.axis = Vec(1, 0, 0); p.arms.wrist = mix(34, -40, u)
        }
    }
    .with { g in g.flatBench(top: benchTop, from: -62, to: 12); g.barbell(plate: 11) }
    .seen(-50, swing: 18, pitch: 11)

    /// Seated, one elbow against the inside of the thigh.
    static let concentrationCurl: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.4, rest: 0.3) { u in
        sitting.with { p in
            p.hips.y = 55.4; p.lean = 42; p.bend = 12; p.chin = -6; p.side = -4; p.legs.at = Vec(39, 0, 30); p.legs.toeOut = 38
            let a = mix(6, 116, u)
            let elbow = Vec(19.5, 52, 34)
            bent(&p.armR, from: Vec(22.5, 79.7, 35.5), elbow: elbow, hand: arc(elbow, 36, a) - Vec(mix(1, 8, u), 0, 0))
            p.armR.axis = Vec(1, 0, 0) + palmUp(a) * 0.12; p.armR.wrist = mix(4, -4, u)
            // The other forearm rests on its thigh, the hand hangs over the knee.
            p.armL.mode = .grip; p.armL.at = Vec(35, 55.5, 51); p.armL.toward = Vec(0.25, -1, -0.2); p.armL.axis = Vec(-1, 0, 0.05); p.armL.wrist = -25; p.armL.fist = 0.5
        }
    }
    .with { g in g.flatBench(top: benchTop, from: -68, to: 5); g.dumbbells([1]) }
    .seen(-24, swing: 18, pitch: 9)

    /// Straight arms, from high in front down to the thighs.
    static let straightArmPulldown: FigMove = .rep(out: 1.2, hold: 0.35, back: 1.5, rest: 0.3) { u in
        stand.with { p in
            p.hips = Vec(0, 93, -11); p.lean = mix(24, 15, u); p.bend = 1; p.chin = -8; p.legs.at = Vec(12, 0, -6)
            let s = shoulder(p.hips, p.lean)
            onBar(&p, 19, arc(Vec(0, s.y, s.z), 62, mix(118, 14, u)), elbows: Vec(1, 0, -0.3), wrist: 4); p.arms.straight = 0.9
        }
    }
    .with { g in
        let top = Vec(0, 196, 82)
        g.behind { g.tower(at: Vec(0, 0, 106), height: 212, arm: top, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - top).length - 38) }) }
        g.shortBar()
        g.cable(from: top, to: { st in (st.grip[0] + st.grip[1]) / 2 })
    }
    .seen(-62, swing: 18)

    /// Both hands on one handle, from high on the left down across the body.
    static let woodchop: FigMove = .rep(out: 1.0, hold: 0.35, back: 1.4, rest: 0.35) { u in
        stand.with { p in
            p.hips = Vec(mix(3, -4, u), mix(93, 86, u), mix(-2, -7, u)); p.lean = mix(1, 19, u); p.turn = mix(12, -16, u); p.twist = mix(28, -26, u); p.look = mix(10, -8, u); p.chin = mix(-6, 4, u)
            p.legs.at = Vec(20, 0, -2.5); p.legs.toeOut = 14; p.legL.heel = 24 * ramp(u, 0.3, 1); p.legL.toeOut = mix(16, 4, u)
            let at = mix3(Vec(37, 165, 36), Vec(14, 126, 58), Vec(-19, 82, 33.5), u), d = mix3(Vec(-0.45, 0.8, -0.35), Vec(0, 1, 0.1), Vec(-0.3, 0.75, 0.6), u).unit
            p.arms.mode = .grip; p.arms.toward = Vec(1, -0.9, -0.2); p.arms.wrist = 4
            p.armL.at = at + d * 5.7; p.armL.axis = d
            p.armR.at = (at - d * 5.7) * Vec(-1, 1, 1); p.armR.axis = d * Vec(-1, 1, 1)
        }
    }
    .with { g in
        let from = Vec(86, 186, 82)
        g.behind { g.tower(at: Vec(110, 0, 82), height: 206, arm: from, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - from).length - 50) }, facing: Vec(-1, 0, 0)) }
        g.moving({ st in .along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2, up: Vec(0, 0, 1)) }) { g.with(.accent) { g.rod(Vec(-10.5, 0, 0), Vec(10.5, 0, 0), 1.5, sides: 18) } }
        for e in [Float(-10), 10] {
            g.cable(from: from, to: { st in (st.grip[0] + st.grip[1]) / 2 + (st.grip[0] - st.grip[1]).unit * e })
        }
    }
    .seen(-22, swing: 20)

    // MARK: Legs

    /// A wide stance with the hands between the knees.
    static let sumoDeadlift: FigMove = .rep(out: 1.5, hold: 0.35, back: 1.4, rest: 0.45) { u in
        stand.with { p in
            p.hips = mix3(Vec(0, 56, -21), Vec(0, 74, -18), Vec(0, 87.4, -3.8), u); p.lean = mix3(48, 43, 0, u); p.bend = 3 * (1 - u); p.chin = mix(-22, 0, u)
            p.legs.at = Vec(37, 0, -2.5); p.legs.toeOut = 38; p.legs.knee = Vec(0.3, 0, 0)
            onBar(&p, 15, mix3(Vec(0, 21, 9.6), Vec(0, 46, 11), Vec(0, 69, 13.2), u), elbows: Vec(0.6, 0, -1), wrist: 3); p.arms.straight = 1
        }
    }
    .with { $0.barbell() }
    .seen(-36, swing: 16)

    /// A front squat that goes straight on into a press.
    static let thruster: FigMove = .rep(out: 1.6, hold: 0.25, back: 1.6, rest: 0.2) { u in
        stand.with { p in
            // The bar rides up on the front of the shoulders; the elbows come down under it as it leaves them.
            let up = ramp(u, 0, 0.62), push = ramp(u, 0.46, 1), free = ramp(u, 0.34, 0.86)
            p.hips = Vec(0, mix(50, 95, up), mix3(-18, -12.6, -1, up)); p.lean = mix(20, -1, up)
            // The head moves back out of the bar's way.
            p.chin = mix(-10, 2, up) - 12 * ramp(u, 0.28, 0.5) * (1 - ramp(u, 0.64, 0.9))
            p.legs.at = Vec(17, 0, -2.5); p.legs.toeOut = 20; p.legs.knee = Vec(0.12, 0, 0)
            let s = shoulder(p.hips, p.lean), rack = trunk(p.hips, p.lean, up: 54.6, out: 10.2)
            onBar(&p, 28, mix3(rack, Vec(0, s.y + 34, s.z + 20), Vec(0, s.y + 60, s.z + 1), push), elbows: mix(Vec(-0.2, -0.56, 0.81), Vec(1, -0.2, 0.45), free), wrist: mix(88, 6, free))
            p.arms.fist = mix(0.8, 1, free); p.arms.reach = 14 * (1 - free); p.arms.straight = lock(1 - push)
        }
    }
    .with { $0.barbell(plate: 17) }
    .seen(-40, swing: 20)

    /// Hips snap forward and the kettlebell floats up to the shoulders.
    static let kettlebellSwing: FigMove = .rep(out: 0.72, hold: 0.06, back: 0.8, rest: 0.1) { u in
        stand.with { p in
            let open = ramp(u, 0, 0.82)
            p.hips = Vec(0, mix3(85, 90.5, 94.6, open), mix3(-25, -13, 1, open)); p.lean = mix(60, -3, open); p.bend = 2 * (1 - open); p.chin = mix(-22, 0, open)
            p.legs.at = Vec(27, 0, -2.5); p.legs.toeOut = 24; p.legs.knee = Vec(0.3, 0, 0)
            let s = shoulder(p.hips, p.lean)
            onBar(&p, 5.9, arc(Vec(0, s.y, s.z), mix(59.5, 60.5, u), mix(-23, 88, u)), elbows: Vec(1, 0, -0.4), wrist: 4); p.arms.straight = 0.95
        }
    }
    .with { g in
        g.kettlebell { st in
            let m = (st.grip[0] + st.grip[1]) / 2, s = (st.joint[Bone.side(0) + Bone.upperArm1] + st.joint[Bone.side(1) + Bone.upperArm1]) / 2
            return .along(st.grip[0] - st.grip[1], at: m, up: s - m)
        }
    }
    .seen(-68, swing: 16)

    /// A big step to the side, sinking over that leg while the other stays straight.
    static let sideLunge: FigMove = .rep(out: 1.4, hold: 0.25, back: 1.3, rest: 0.3) { u in
        stand.with { p in
            let step = ramp(u, 0, 0.6), sink = ramp(u, 0.25, 1)
            p.hips = Vec(mix(0, 60, ramp(u, 0, 0.92)), mix(95.2, 60, sink) - 3 * sin(.pi * step), mix(0, -22, sink)); p.lean = 36 * sink; p.bend = 3 * sink; p.chin = -16 * sink; p.tilt = -2 * sink
            p.legL.at = Vec(11 + 72 * step, 7 * sin(.pi * step), -2.5); p.legL.toeOut = 10 + 6 * step; p.legR.at = Vec(11, 0, -2.5); p.legR.toeOut = 6
            // Hands together in front of the chest.
            p.arms.mode = .flat; p.arms.space = .chest; p.arms.at = Vec(2, 8, 30); p.arms.axis = Vec(0, 0.8, 0.6); p.arms.palm = Vec(-1, 0, 0); p.arms.toward = Vec(0.8, -0.8, 0); p.arms.fist = 0.12
        }
    }
    .seen(-14, swing: 20)

    /// Back flat against a wall, thighs level.
    static let wallSit: FigMove = .hold(FigPose().with { p in
        p.hips = Vec(0, 50, 0); p.lean = -1; p.chin = 0
        p.legs.at = Vec(13, 0, 40.5); p.legs.toeOut = 6
        p.arms.mode = .flat; p.arms.at = Vec(16, 62.6, 24); p.arms.axis = Vec(-0.1, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(0.8, -0.2, -1); p.arms.fist = 0.15
    })
    .with { g in g.behind { g.wall(z: -11.4, height: 200, wide: 130) } }
    .seen(-52, swing: 20, pitch: 8)

    /// Seated, the knees under a pad, up onto the balls of the feet.
    static let seatedCalfRaise: FigMove = .rep(out: 0.9, hold: 0.45, back: 1.1, rest: 0.25) { u in
        FigPose().with { p in
            let h = mix(-13, 34, u)
            p.hips = Vec(0, 56, -27); p.lean = 3; p.chin = 4
            p.legs.at = Vec(11, 9, 11); p.legs.heel = h; p.legs.toeOut = 2
            p.arms.mode = .grip; p.arms.at = Vec(26, 53, -14); p.arms.axis = Vec(0, 0.1, 1); p.arms.toward = Vec(0.6, 0, -1); p.arms.wrist = 6
        }
    }
    .with { g in
        g.woodBox(Vec(0, 4.5, 34), Vec(52, 9, 26))
        g.plainPad(Vec(0, 44.1, -25), Vec(38, 7, 30)); g.post(Vec(0, 21, -27), Vec(8, 40, 8)); g.post(Vec(0, 2.5, -27), Vec(50, 5, 8)); g.post(Vec(0, 2.5, -4), Vec(8, 5, 54))
        for s in [Float(-1), 1] { g.with(.accent) { g.rod(Vec(s * 26, 52.2, -22), Vec(s * 26, 53.8, -6), 1.5) }; g.strut(Vec(s * 26, 51.4, -20), Vec(s * 17, 42, -22), 3) }
        // The pad over the knees turns with them around a hinge at the front.
        let hub = Vec(0, 46, 46), knee: (FigState) -> Vec = { st in (st.joint[Bone.side(0) + Bone.shin1] + st.joint[Bone.side(1) + Bone.shin1]) / 2 }
        g.post(Vec(0, 23, 48), Vec(8, 46, 8)); g.post(Vec(0, 2.5, 50), Vec(46, 5, 8))
        g.with(.hub) { g.rod(hub - Vec(6, 0, 0), hub + Vec(6, 0, 0), 4.4, sides: 24) }
        g.moving({ st in .span(hub, knee(st) + Vec(0, 15.6, -3)) }) { g.post(Vec(0.5, 0, 0), Vec(1, 5, 5)) }
        g.moving({ st in .move(knee(st)) }) { g.roller(Vec(0, 12.3, -4), half: 24, 4.6) }
    }
    .seen(-56, swing: 18)
}

extension FigMoves {
    // MARK: Core

    /// Sitting back with the feet off the floor, a ball from one side to the other.
    static let russianTwist: FigMove = .cycle(seconds: 2.8) { t in
        FigPose().with { p in
            let s = sin(2 * .pi * t), w = s * (1.3 - 0.3 * s * s)
            p.hips = Vec(0, 9.5, 0); p.lean = -40; p.bend = 20; p.chin = 4; p.twist = 34 * w; p.turn = 3 * w; p.look = 10 * w
            p.legs.mode = .angles; p.legs.hip = 82; p.legs.bend = 42; p.legs.out = 1; p.legs.point = 10; p.legs.turn = 1
            // The ball stays in front of the chest while the shoulders turn, and dips toward the floor at each side.
            let ball = Vec(7 * w, 1 - 9 * abs(w), 33 - 3 * abs(w))
            p.arms.mode = .flat; p.arms.space = .chest; p.arms.fist = 0.14; p.arms.palm = Vec(-1, 0, 0); p.arms.axis = Vec(0.1, 0.25, 1); p.arms.toward = Vec(1, -0.8, -0.2)
            p.armL.at = ball + Vec(9.4, 0, 0); p.armR.at = ball * Vec(-1, 1, 1) + Vec(9.4, 0, 0)
        }
    }
    .with { g in
        g.floorMat(from: -40, to: 44)
        g.moving({ st in .along(st.rest[0] - st.rest[1], at: (st.rest[0] + st.rest[1]) / 2) }) { g.ball(Vec(), 9.2) }
    }
    .seen(-42, swing: 18, pitch: 11)

    static let bicycleCrunch: FigMove = .cycle(seconds: 2.2) { t in
        matted.with { p in
            // One knee comes in while the opposite elbow turns toward it and the other leg reaches out. Turning to the
            // left brings the right elbow over, so it's the left knee that comes in.
            let c = cos(2 * .pi * t), w = c * (1.25 - 0.25 * c * c)
            p.bend = 44; p.chin = 10; p.twist = 32 * w
            p.legs.mode = .angles; p.legs.out = 2; p.legs.turn = 1; p.legs.point = 14
            p.legL.hip = 65 + 51 * w; p.legL.bend = 64 + 50 * w; p.legR.hip = 65 - 51 * w; p.legR.bend = 64 - 50 * w
            handsByHead(&p)
        }
    }
    .with { $0.floorMat(from: -88, to: 92) }
    .seen(-60, swing: 18, pitch: 13)

    static let sitUp: FigMove = .rep(out: 1.4, hold: 0.25, back: 1.4, rest: 0.25) { u in
        matted.with { p in
            // The spine rolls up piece by piece, then the hips fold.
            p.lean = mix(-90, -26, ramp(u, 0.25, 1)); p.bend = 44 * sin(.pi * 0.62 * u); p.chin = mix(-12, 8, u); p.hips.y = mix(8.6, 9.6, ramp(u, 0.25, 1))
            p.legs.at = Vec(13, 0.9, 38); p.legs.toeOut = 6; p.legs.knee = Vec(0.1, 0.9, 0)
            handsByHead(&p)
        }
    }
    .with { $0.floorMat(from: -88, to: 62) }
    .seen(-62, swing: 18, pitch: 11)

    /// Arms and straight legs meet over the hips.
    static let vUp: FigMove = .rep(out: 1.35, hold: 0.25, back: 1.6, rest: 0.25) { u in
        matted.with { p in
            p.lean = mix(-91, -46, u); p.bend = mix(0, 30, u); p.chin = mix(-10, 6, u); p.hips.y = mix(8.9, 9.6, u)
            p.legs.mode = .angles; p.legs.hip = mix(2, 82, u); p.legs.bend = mix(3, 8, u); p.legs.out = 1; p.legs.point = 30; p.legs.turn = 2
            p.arms.raise = mix(170, 98, u); p.arms.plane = 10; p.arms.elbow = 6; p.arms.toward = Vec(0, 0.4, -1); p.arms.fist = 0.2; p.arms.wrist = 0; p.arms.turn = mix(30, -40, u)
        }
    }
    .with { $0.floorMat(from: -122, to: 98) }
    .seen(-66, swing: 18, pitch: 10)

    /// In a high plank, one knee after the other drives in under the chest.
    static let mountainClimber: FigMove = {
        let back = toes(74), y: Float = 58.2
        let z = back.z + (130.9 * 130.9 - (y - back.y) * (y - back.y)).squareRoot()
        return FigMove.cycle(seconds: 1.5) { t in
            FigPose().with { p in
                (p.hips, p.lean) = plank(shoulderY: y, shoulderZ: z, ankle: back)
                let l = ramp(t, 0, 0.22) * (1 - ramp(t, 0.27, 0.49)), r = ramp(t, 0.5, 0.72) * (1 - ramp(t, 0.77, 0.99)), k = max(l, r)
                p.hips.y += 3.5 * k; p.lean += 0.8 * k; p.bend = 6 * k; p.chin = -14
                func drive(_ leg: inout FigLeg, _ k: Float) {
                    foot(&leg, ankle: mix3(Vec(8, back.y, back.z), Vec(8, 28.5, 32), Vec(9, 27, 63), k), tip: 60 * ramp(k, 0, 0.7), heel: 74 * (1 - ramp(k, 0, 0.7)))
                    leg.toeOut = 0; leg.knee = Vec(0, -1, 0.6 * k)
                }
                drive(&p.legL, l); drive(&p.legR, r)
                p.arms.mode = .flat; p.arms.at = Vec(22, 0, z + 4); p.arms.axis = Vec(0.12, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(0.75, -0.9, -0.6); p.arms.fist = 0
            }
        }
        .seen(-64, swing: 18, pitch: 11)
    }()

    /// On hands and knees, one arm and the opposite leg reach away.
    static let birdDog: FigMove = .cycle(seconds: 5.2) { t in
        allFours.with { p in
            let a = ramp(t, 0.03, 0.18) * (1 - ramp(t, 0.31, 0.47)), b = ramp(t, 0.53, 0.68) * (1 - ramp(t, 0.81, 0.97))
            p.hips.x = 2.5 * (b - a) * -1; p.chin = -14
            let s = shoulder(p.hips, p.lean)
            func reach(_ arm: inout FigArm, _ k: Float) { arm.at = arc(Vec(21 - 3 * k, s.y, s.z), mix(56.9, 66, k), mix(2, 96, k)) }
            func stretch(_ leg: inout FigLeg, _ k: Float) {
                foot(&leg, ankle: mix3(Vec(10, 5.05, -44.2), Vec(10, 22, -68), Vec(10, 53, -85.4), k), tip: mix(180, 104, k)); leg.toeOut = 0; leg.knee = Vec(0, -1, 2)
            }
            reach(&p.armL, a); stretch(&p.legR, a); reach(&p.armR, b); stretch(&p.legL, b)
        }
    }
    .with { $0.floorMat(from: -66, to: 62) }
    .seen(-72, swing: 18, pitch: 10)

    /// Face down, arms and legs lifted off the floor.
    static let superman: FigMove = .rep(out: 1.0, hold: 0.7, back: 1.2, rest: 0.35) { u in
        FigPose().with { p in
            p.hips = Vec(0, 13.6, 0); p.lean = mix(88, 84, u); p.bend = mix(0, -20, u); p.chin = mix(-4, -16, u)
            p.legs.mode = .angles; p.legs.hip = mix(-1, -16, u); p.legs.bend = 3; p.legs.out = 5; p.legs.point = 44; p.legs.turn = 3
            p.arms.raise = mix(176, 172, u); p.arms.plane = 30; p.arms.elbow = mix(3, 9, u); p.arms.toward = Vec(-0.4, 0.2, 1); p.arms.fist = mix(0.06, 0.2, u); p.arms.wrist = 0; p.arms.turn = -40
        }
    }
    .with { $0.floorMat(from: -104, to: 124) }
    .seen(-66, swing: 18, pitch: 12)

    // MARK: Hips and hamstrings

    /// On all fours, one bent leg pressed up toward the ceiling.
    static let gluteKickback: FigMove = .rep(out: 1.0, hold: 0.4, back: 1.2, rest: 0.25) { u in
        allFours.with { p in
            p.hips.x = 2; p.chin = -12
            let a = mix(0, -98, u), knee = arc(Vec(10, p.hips.y, 0), 42.2, a), shin = Vec(0, sin(rad(-a)), -cos(rad(a)))
            foot(&p.legR, ankle: knee + shin * 44.2, tip: 180); p.legR.toeOut = 0; p.legR.knee = Vec(0, -1, 3 - 4 * u)
        }
    }
    .with { $0.floorMat(from: -66, to: 62) }
    .seen(-70, swing: 16, pitch: 10)

    /// Hips on a 45° pad, feet locked: the trunk hinges down and comes back in line with the legs.
    static let backExtension: FigMove = {
        let ankle = Vec(0, 27, -56), tilt: Float = 45, d = Vec(0, cos(rad(tilt)), sin(rad(tilt))), n = Vec(0, -sin(rad(tilt)), cos(rad(tilt)))
        let hips = ankle + d * 85.6
        return FigMove.rep(out: 1.4, hold: 0.4, back: 1.6, rest: 0.3) { v in
            FigPose().with { p in
                let u = 1 - v
                p.hips = hips; p.lean = mix(43, 109, u); p.bend = mix(-3, 14, u); p.chin = mix(-6, 4, u)
                foot(&p.legs, ankle: ankle + Vec(9, 0, 0), tip: tilt); p.legs.toeOut = 4; p.legs.knee = Vec(0, 0, 0)
                handsByHead(&p)
            }
        }
        .with { g in
            let pad = hips - d * 23.5 + n * 17.1, sole = ankle - d * 11.2
            for s in [Float(-1), 1] { g.plainPad(pad + Vec(s * 10, 0, 0), Vec(17, 22, 7), turn: Quat(tilt, about: Vec(1, 0, 0))) }
            g.post(sole + n * 5, Vec(44, 3, 30), turn: Quat(tilt, about: Vec(1, 0, 0)))
            g.roller(ankle + d * 9 - n * 9.6, half: 21, 4.4)
            // The frame under it.
            g.strut(sole - d * 3 + n * 6, pad + n * 6.5 - d * 6, 6); g.strut(Vec(0, 3, pad.z + 24), pad + n * 6.5, 6); g.strut(Vec(0, 3, sole.z - 8), sole - d * 3 + n * 4, 6)
            g.post(Vec(0, 2.5, (pad.z + 24 + sole.z - 8) / 2), Vec(8, 5, pad.z - sole.z + 36)); g.post(Vec(0, 2.5, pad.z + 26), Vec(54, 5, 8)); g.post(Vec(0, 2.5, sole.z - 10), Vec(54, 5, 8))
            for s in [Float(-1), 1] { g.strut(Vec(s * 23, sole.y + 2, sole.z + 2), ankle + d * 9 - n * 9.6 + Vec(s * 23, 0, 0), 3.4) }

        }
        .seen(-68, swing: 18, pitch: 9)
    }()

    /// Kneeling with the ankles held down, the straight body lowered as slowly as the hamstrings can.
    static let nordicCurl: FigMove = .rep(out: 2.2, hold: 0.15, back: 1.6, rest: 0.4) { u in
        FigPose().with { p in
            let a = mix(2, 57, u), knee = Vec(0, 8.4, 0)
            p.hips = knee + Vec(0, cos(rad(a)), sin(rad(a))) * 42.1; p.lean = a + 3; p.bend = 1; p.chin = -8 * u
            kneel(&p.legL, x: 10, z: -44.2); p.legL.at.y += 2.8; p.legR = p.legL
            p.arms.raise = mix(28, 66, u); p.arms.plane = 24; p.arms.elbow = mix(118, 84, u); p.arms.toward = Vec(-0.3, 0.6, 0.7); p.arms.turn = -70; p.arms.fist = 0.2; p.arms.wrist = 26
        }
    }
    .with { g in
        g.with(.mat) { g.box(Vec(0, 1.9, -8), Vec(60, 3.8, 34), round: 1.4) }
        g.roller(Vec(0, 18, -33.5), half: 26, 4.6)
        for s in [Float(-1), 1] { g.post(Vec(s * 29, 9.5, -33.5), Vec(5, 19, 7)); g.post(Vec(s * 29, 2, -37), Vec(7, 4, 48)) }
        g.post(Vec(0, 2, -58), Vec(58, 4, 7))
    }
    .seen(-68, swing: 18, pitch: 9)

    /// The seated machine that opens (or closes) the legs against pads at the knees.
    static func hipMachine(open: Bool) -> FigMove {
        let hips = Vec(0, 57, -10)
        return FigMove.rep(out: 1.0, hold: 0.4, back: 1.3, rest: 0.25) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = -9; p.chin = 4
                p.legs.mode = .angles; p.legs.hip = 80; p.legs.bend = 86; p.legs.turn = 2; p.legs.point = 0; p.legs.out = open ? mix(4, 34, u) : mix(36, 5, u)
                p.arms.mode = .grip; p.arms.at = Vec(27, 53, -8); p.arms.axis = Vec(0, 0.1, 1); p.arms.toward = Vec(0.6, 0, -1); p.arms.wrist = 6
            }
        }
        .with { g in
            seat(g, hips: hips, lean: -9)
            for s in 0..<2 {
                let f: Float = s == 0 ? 1 : -1, b = Bone.side(s), hub = Vec(10.8 * f, 42, hips.z)
                g.with(.accent) { g.rod(Vec(27 * f, 52, -17), Vec(27 * f, 54, 1), 1.5) }; g.strut(Vec(27 * f, 51, -15), Vec(17 * f, 42, -12), 3)
                // A lever under each thigh, its pad beside the knee and a rest under the foot.
                let thigh: (FigState) -> Mat4 = { st in let k = st.joint[b + Bone.shin1]; return .along((k - hub) * Vec(1, 0, 1), at: hub) }
                g.moving(thigh) {
                    g.with(.hub) { g.rod(Vec(0, -3, 0), Vec(0, 3, 0), 4.4, sides: 24) }
                    g.post(Vec(14.5, -1, 0), Vec(33, 4.5, 5))
                }
                let side: Float = open ? f : -f
                g.moving({ st in
                    let k = st.joint[b + Bone.shin1], h = st.joint[b + Bone.thigh1]
                    return .along((k - h).unit, at: k, up: Vec(0, 1, 0))
                }) {
                    g.with(.pad) { g.box(Vec(-7, 0, -side * 10.2), Vec(18, 15, 5.4), round: 2.4) }
                    g.strut(Vec(-6, -6, -side * 13), Vec(-2, -14, -side * 8), 3)
                }
                g.moving({ st in Mat4(st.turn[b + Bone.foot], at: st.joint[b + Bone.foot]) }) { g.post(Vec(0, -10.7, 5), Vec(12, 2.2, 28)) }
            }
            g.post(Vec(0, 40, -12), Vec(30, 5, 8))
        }
        .seen(-28, swing: 20, pitch: 10)
    }

    /// Standing at a low cable, one straight leg swept back.
    static let cableKickback: FigMove = .rep(out: 1.0, hold: 0.4, back: 1.2, rest: 0.25) { u in
        stand.with { p in
            p.hips = Vec(4, 93.8, -8); p.lean = mix(20, 27, u); p.chin = -10; p.legL.at = Vec(6, 0, -6); p.legL.toeOut = 4
            p.legR.mode = .angles; p.legR.hip = mix(42, -14, u); p.legR.bend = mix(42, 9, u) + 14 * sin(.pi * u); p.legR.out = 2; p.legR.point = mix(-18, 4, u); p.legR.turn = 2
            // Both hands on the machine for balance.
            p.arms.mode = .grip; p.arms.at = Vec(17, 116, 53.5); p.arms.axis = Vec(0, 1, 0); p.arms.toward = Vec(0.7, -1, -0.2); p.arms.wrist = 6
        }
    }
    .with { g in
        let low = Vec(-14, 15, 46)
        g.tower(at: Vec(0, 0, 66), height: 204, arm: Vec(0, 15, 62), pulled: { st in max(0, (st.joint[Bone.side(1) + Bone.foot] - low).length - 26) })
        g.post(Vec(-7, 15, 56), Vec(20, 5, 5)); g.post(Vec(-14, 15, 51), Vec(5, 5, 12)); g.pulley(low, facing: Vec(1, 0, 0))
        for s in [Float(-1), 1] { g.with(.accent) { g.rod(Vec(s * 17, 104, 53.5), Vec(s * 17, 128, 53.5), 1.6) }; g.post(Vec(s * 17, 104, 58), Vec(4, 4, 10)); g.post(Vec(s * 17, 128, 58), Vec(4, 4, 10)) }
        let cuff: (FigState) -> Vec = { st in let a = st.joint[Bone.side(1) + Bone.foot], k = st.joint[Bone.side(1) + Bone.shin1]; return a + (k - a).unit * 7 }
        g.moving({ st in .along(st.joint[Bone.side(1) + Bone.shin1] - st.joint[Bone.side(1) + Bone.foot], at: cuff(st)) }) { g.unsolid { g.with(.belt) { g.rod(Vec(-3, 0, 0), Vec(3, 0, 0), 5, sides: 26) } } }
        g.cable(from: low, to: { st in cuff(st) + (low - cuff(st)).unit * 5 })
    }
    .seen(-76, swing: 16)
}
