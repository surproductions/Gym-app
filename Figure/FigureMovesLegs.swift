import Foundation

// The exercises. Positions are in centimetres: the floor is at 0, the figure looks along z and its left is x.

enum FigMoves {
    // MARK: Building blocks

    /// Standing easily, arms by the sides.
    static let stand = FigPose().with {
        $0.hips = Vec(0, 95.2, 0)
        $0.arms.raise = 9; $0.arms.plane = 62; $0.arms.elbow = 11; $0.arms.fist = 0.5
        $0.legs.at = Vec(11, 0, -2.5)
    }
    /// The same with a weight hanging from each hand.
    static let carrying = stand.with { $0.arms.raise = 10; $0.arms.plane = 88; $0.arms.elbow = 6; $0.arms.fist = 1; $0.arms.wrist = 2 }

    /// The left shoulder's place for a hip position and a lean, with a straight back.
    static func shoulder(_ h: Vec, _ lean: Float) -> Vec { h + Quat(lean, about: Vec(1, 0, 0)) * Vec(20.8, 45.2, 2.5) }
    /// A point next to the trunk: `up` from the hips along the back, `out` in front of the hip joints.
    static func trunk(_ h: Vec, _ lean: Float, up: Float, out: Float) -> Vec { h + Quat(lean, about: Vec(1, 0, 0)) * Vec(0, up, out) }

    static func mix3(_ a: Vec, _ b: Vec, _ c: Vec, _ u: Float) -> Vec {
        // A smooth curve that starts at a, passes b halfway and ends at c.
        let m = b * 2 - (a + c) * 0.5
        return mix(mix(a, m, u), mix(m, c, u), u)
    }
    static func mix3(_ a: Float, _ b: Float, _ c: Float, _ u: Float) -> Float { let m = b * 2 - (a + c) * 0.5; return mix(mix(a, m, u), mix(m, c, u), u) }

    /// Both hands around a straight bar, palms toward the body or down (`over`) or up/away (`under`).
    static func onBar(_ p: inout FigPose, _ x: Float, _ at: Vec, under: Bool = false, elbows: Vec = Vec(0.4, 0, -1), wrist: Float = 6) {
        p.arms.mode = .grip; p.arms.space = .world; p.arms.at = Vec(x, at.y, at.z); p.arms.axis = Vec(under ? 1 : -1, 0, 0)
        p.arms.toward = elbows; p.arms.fist = 1; p.arms.wrist = wrist
    }

    /// `straight` for hands that start a repetition on straight arms (u = 0) and come in: it lets go early, and in such
    /// a way that they still move evenly.
    static func lock(_ u: Float) -> Float { (1 - u) / (1 + 7 * u) }

    /// Holding a bar that lies across the upper back.
    static func barOnBack(_ p: inout FigPose) {
        p.arms.mode = .grip; p.arms.space = .chest; p.arms.at = Vec(37, 17.4, -4.6); p.arms.axis = Vec(-1, 0, 0)
        p.arms.toward = Vec(0.25, -1, -0.45); p.arms.fist = 1; p.arms.wrist = 14
    }
    static func backBar(_ g: FigGear) {
        g.barbell(place: { st in
            guard let b = FigureBody.current else { return .same }
            return Mat4(st.turn[Bone.chest], at: st.place(Vec(0, 147.1, -9.5), on: Bone.chest, b))
        })
    }

    // MARK: Hip hinges

    enum Held { case barbell, dumbbells, none }

    static func romanianDeadlift(_ held: Held = .barbell) -> FigMove {
        .rep(out: 1.7, hold: 0.25, back: 1.3) { u in
            stand.with { p in
                // The hips travel back, the shins stay upright and the bar slides down the legs.
                p.hips = Vec(0, mix3(95.2, 93.6, 89, u), mix3(-3.5, -15, -26, u))
                p.lean = 72 * u; p.bend = 3 * u; p.chin = -14 * u
                p.legs.at = Vec(11.5, 0, -2.5)
                if held == .barbell {
                    onBar(&p, 27, Vec(0, mix3(79.5, 66.5, 41, u), mix3(13.3, 12.8, 12.4, u)), elbows: Vec(0.6, 0, -1), wrist: 3)
                } else {
                    onBar(&p, 21, Vec(0, mix3(81.5, 69.5, 44, u), mix3(21.3, 23, 19.5, u)), elbows: Vec(0.6, 0, -1), wrist: 3)
                    p.arms.axis = Vec(-1, 0, -0.45)
                }
                p.arms.straight = 1
            }
        }
        .with { g in if held == .barbell { g.barbell() } else { g.dumbbells() } }
        .seen(-46, swing: 14)
    }

    static func singleLegDeadlift(_ held: Held = .dumbbells) -> FigMove {
        .rep(out: 1.8, hold: 0.3, back: 1.4) { u in singleLegHinge(u, held) }
            .with { if held != .none { $0.dumbbells() } }.seen(-62, swing: 16)
    }

    private static func singleLegHinge(_ u: Float, _ held: Held) -> FigPose {
        carrying.with { p in
            p.hips = Vec(7 * u + 1, mix3(95.2, 94.4, 92, u), mix(0, -9, u))
            p.lean = 74 * u; p.bend = 3 * u; p.chin = -12 * u
            p.legL.at = Vec(9, 0, -2.5); p.legL.knee = Vec(0.1, 0, 0)
            // The other leg swings back in line with the trunk.
            p.legR.mode = .angles; p.legR.hip = 7 + 6 * sin(.pi * u); p.legR.bend = mix(22, 10, u) + 34 * sin(.pi * min(1, u * 1.5)); p.legR.point = mix(-12, 20, ramp(u, 0.25, 0.9)); p.legR.out = 3
            let s = shoulder(p.hips, p.lean)
            // The weights hang straight down from the shoulders.
            p.arms.mode = .grip; p.arms.at = Vec(mix(30, 23, u), s.y - mix(61.5, 60, u), s.z - mix(0.5, 1, u) + 9 * sin(.pi * u))
            p.armL.at.x += p.hips.x; p.armR.at.x -= p.hips.x
            p.arms.axis = mix(Vec(0, 0, 1), Vec(-0.8, 0, 0.6), u); p.arms.toward = Vec(0.5, 0, -1); p.arms.wrist = 2; p.arms.straight = 1
            if held == .none { p.arms.fist = 0.35 }
        }
    }

    static let deadlift: FigMove = .rep(out: 1.5, hold: 0.35, back: 1.4, rest: 0.45) { u in
        stand.with { p in
            // From the floor: the back angle holds while the knees open, then the hips drive through.
            p.hips = mix3(Vec(0, 65.5, -29.4), Vec(0, 82, -24.5), Vec(0, 95.1, -3.8), u)
            p.lean = mix3(60, 54, 0, u); p.bend = 4 * (1 - u); p.chin = mix(-26, 0, u)
            p.legs.at = Vec(11, 0, -2.5); p.legs.toeOut = 12
            onBar(&p, 25, mix3(Vec(0, 21, 10.6), Vec(0, 48.5, 11.6), Vec(0, 77, 13.4), u), elbows: Vec(0.6, 0, -1), wrist: 3)
            p.arms.straight = 1
        }
    }
    .with { $0.barbell() }.seen(-44, swing: 14)

    static let goodMorning: FigMove = .rep(out: 1.7, hold: 0.25, back: 1.3) { u in
        stand.with { p in
            // The hips go back as far as the chest comes forward, so the bar stays over the feet.
            p.hips = Vec(0, mix3(95.2, 93, 86.5, u), mix3(1, -17, -37, u))
            p.lean = 66 * u + 3; p.bend = 2 * u; p.chin = -16 * u
            p.legs.at = Vec(14, 0, -2.5); p.legs.toeOut = 12
            barOnBack(&p)
        }
    }
    .with(backBar).seen(-44, swing: 14)

    static let pullThrough: FigMove = .rep(out: 1.3, hold: 0.4, back: 1.5, rest: 0.3) { u in
        let v = 1 - u
        return stand.with { p in
            p.hips = Vec(0, mix3(95.2, 93, 86, v), mix3(1, -12, -25, v))
            p.lean = 68 * v - 2; p.bend = 3 * v; p.chin = -14 * v
            p.legs.at = Vec(24, 0, -2.5); p.legs.toeOut = 18
            // Straight arms; the rope runs back between the legs.
            p.arms.mode = .grip; p.arms.at = mix3(Vec(3.6, 80, 26.5), Vec(3.6, 67, 21.5), Vec(3.6, 40, 3), v)
            p.arms.axis = mix(Vec(-0.1, 0.5, 0.85), Vec(-0.1, 0.27, 0.96), v); p.arms.toward = Vec(1, 0, -0.6); p.arms.wrist = 2; p.arms.straight = 1
        }
    }
    .with { g in
        let low = Vec(0, 16, -92)
        g.behind { g.tower(at: Vec(0, 0, -112), height: 150, arm: low, pulled: { st in max(0, ((st.grip[0] + st.grip[1]) / 2 - low).length - 74) }, facing: Vec(0, 0, 1)) }
        ropeBetween(g, from: low)
    }
    .seen(-72, swing: 14)

    /// A rope: the cable's end splits in two, one strand to each hand.
    static func ropeBetween(_ g: FigGear, from a: Vec, _ strand: Float = 16) {
        let knot: (FigState) -> Vec = { st in
            let m = (st.grip[0] + st.grip[1]) / 2, half = (st.grip[0] - st.grip[1]).length / 2
            return m + (a - m).unit * max(4, (strand * strand - min(half, strand - 1) * min(half, strand - 1)).squareRoot())
        }
        g.cable(from: a, to: knot)
        for s in 0..<2 {
            g.moving({ st in .span(knot(st), st.grip[s] - st.gripAxis[s] * 0) }) { g.with(.accent) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 1.15, sides: 12) } }
            g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-5.5, 0, 0), Vec(5.5, 0, 0), 1.35, sides: 14); g.rod(Vec(-7.2, 0, 0), Vec(-5.2, 0, 0), 2.2, sides: 16) } }
        }
    }

    static func hipThrust(bench: Bool) -> FigMove {
        let top: Float = bench ? 40 : 0
        return FigMove.rep(out: 1.0, hold: 0.5, back: 1.1, rest: 0.35) { u in
            FigPose().with { p in
                p.chin = mix(20, 34, u)
                if bench {
                    // The shoulder blades stay on the edge of the bench and the hips swing up to level with them.
                    p.lean = mix(-52, -89, u); p.bend = mix(3, 0, u)
                    let blades = Vec(0, 40 + 8.4, -37)
                    p.hips = blades - Quat(p.lean, about: Vec(1, 0, 0)) * Vec(0, 36, 0)
                    p.legs.at = Vec(15, 0, 40)
                } else {
                    // The shoulder blades and the head stay on the mat; the spine rolls up from the hips.
                    p.lean = mix(-90, -128, u); p.bend = mix(0, 24, u); p.chin = mix(-13, 26, u)
                    p.hips = Vec(0, mix3(8.4, 17.3, 25.4, u), mix3(0, -1.3, -4.7, u))
                    p.legs.at = Vec(14, 0, 31)
                }
                p.legs.toeOut = 10; p.legs.knee = Vec(0.15, 0.6, 0)
                if bench {
                    // The bar sits in the crease of the hips, a little further up the belly the more they fold.
                    p.arms.mode = .grip; p.arms.space = .pelvis; p.arms.at = mix3(Vec(31, 9.8, 22), Vec(31, 7.4, 21.4), Vec(31, 4.3, 19), u); p.arms.axis = Vec(-1, 0, 0); p.arms.toward = Vec(1, 0, -0.8); p.arms.wrist = 4
                } else {
                    p.arms.mode = .flat; p.arms.at = Vec(30, 0.3, 11); p.arms.axis = Vec(0.1, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(1, 0.1, 1); p.arms.fist = 0
                }
            }
        }
        .with { g in
            if bench {
                g.plainPad(Vec(0, top - 3.4, -50), Vec(112, 6.8, 29))
                g.post(Vec(0, top - 9, -50), Vec(96, 5, 7))
                for s in [Float(-1), 1] { g.post(Vec(s * 38, (top - 9) / 2, -50), Vec(6, top - 9, 6)); g.post(Vec(s * 38, 2.2, -50), Vec(6, 4.4, 42)) }
                g.barbell()
                // The pad that wraps the bar over the hips.
                g.moving(FigGear.bar) { g.with(.pad) { g.rod(Vec(-19, 0, 0), Vec(19, 0, 0), 3.3, sides: 22) } }
            } else { g.floorMat(from: -78, to: 48) }
        }
        .seen(bench ? -40 : -58, swing: 16, pitch: 10)
    }

    static let calfRaise: FigMove = .rep(out: 0.9, hold: 0.45, back: 1.1, rest: 0.25) { u in
        carrying.with { p in
            let h = mix(-13, 38, u)
            p.legs.at = Vec(10, 9, -2.5); p.legs.heel = h; p.legs.toeOut = 5
            // The ankles rise around the balls of the feet; the legs stay straight.
            p.hips = Vec(0, 103.2 + (h > 0 ? 13.7 * sin(rad(h)) : 14.5 * sin(rad(h))) - 2.2 * (1 - cos(rad(h))), 3.0 + 1.5 * u)
        }
    }
    .with { g in
        g.dumbbells()
        g.woodBox(Vec(0, 4.5, 21), Vec(56, 9, 26))
    }
    .seen(-50)

    // MARK: Squats

    enum SquatLoad { case bar, goblet, body, front }

    static func squat(_ load: SquatLoad) -> FigMove {
        .rep(out: 1.5, hold: 0.2, back: 1.2) { u in
            stand.with { p in
                let deep: Float = load == .goblet || load == .body ? 47 : 50
                // Hips back and down together; the weight stays over the middle of the feet.
                let lean: Float = load == .front ? 20 : (load == .goblet ? 26 : (load == .body ? 34 : 38))
                let back: Float = load == .front ? -18 : (load == .goblet ? -20 : -23)
                p.hips = Vec(0, mix(95, deep, u), mix3(load == .bar ? 2 : -1, back * 0.7, back, u))
                p.lean = mix(load == .bar ? 5 : 1, lean, u); p.bend = (load == .front ? -3 : 2) * u; p.chin = -lean * 0.5 * u
                p.legs.at = Vec(17, 0, -2.5); p.legs.toeOut = 20; p.legs.knee = Vec(0.12, 0, 0)
                switch load {
                case .bar: barOnBack(&p)
                case .goblet:
                    p.arms.mode = .grip; p.arms.space = .chest; p.arms.at = Vec(6.4, 6, 30); p.arms.axis = Vec(0, 1, 0.12); p.arms.toward = Vec(0.5, -1, 0); p.arms.wrist = 6
                case .front:
                    // The bar lies on the front of the shoulders, close to the throat, and the elbows point forward: the
                    // hands only keep it there, bent far back.
                    p.arms.mode = .grip; p.arms.space = .chest; p.arms.at = Vec(29, 19.9, 14.6); p.arms.axis = Vec(-1, 0, 0); p.arms.toward = Vec(-0.25, -0.5, 0.84); p.arms.wrist = 88; p.arms.fist = 0.8; p.arms.reach = 14
                case .body:
                    p.arms.raise = mix(10, 118, u); p.arms.plane = mix(60, 6, u); p.arms.elbow = 10; p.arms.fist = 0.25; p.arms.turn = -30 * u
                }
            }
        }
        .with { g in
            switch load {
            case .bar: backBar(g)
            case .goblet:
                g.kettlebell { st in
                    let up = (st.gripAxis[0] + st.gripAxis[1]).unit
                    var m = Mat4.along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2 + up * 3.4, up: up)
                    m.w.w = 1
                    return m
                }
            case .front:
                g.barbell()
            case .body: break
            }
        }
        .seen(load == .bar ? -40 : -46)
    }

    static func pistol(box: Bool, held: Bool = false) -> FigMove {
        .rep(out: 1.7, hold: 0.25, back: 1.3) { u in
            stand.with { p in
                p.hips = Vec(mix(6, 8.5, u), mix(95, box ? 53 : 42, u), mix3(0, -13, box ? -23 : -18, u))
                p.lean = mix(0, box ? 34 : 38, u); p.bend = mix(0, box ? 4 : 14, u); p.chin = -18 * u
                p.legL.at = Vec(8.5, 0, -2.5); p.legL.toeOut = 6
                p.legR.mode = .angles; p.legR.hip = 27 + (box ? 80 : 95) * u + 34 * u * (1 - u); p.legR.bend = mix(16, 8, u); p.legR.out = 3; p.legR.point = 4; p.legR.turn = 2
                p.arms.raise = mix(12, 116, u); p.arms.plane = mix(55, 6, u); p.arms.elbow = 8; p.arms.fist = 0.25; p.arms.turn = -30 * u
                if held {
                    // One hand on a post for balance.
                    p.armL.mode = .grip; p.armL.fist = 1; p.armL.at = Vec(27, 100, 36); p.armL.axis = Vec(0, 1, 0); p.armL.toward = Vec(0.7, -1, -0.2); p.armL.wrist = 6
                }
            }
        }
        .with { g in
            if box { g.woodBox(Vec(4, 22, -39), Vec(52, 44, 38)) }
            if held { g.with(.chrome) { g.rod(Vec(27, 2, 36), Vec(27, 168, 36), 1.7, sides: 20) }; g.post(Vec(27, 1.6, 36), Vec(26, 3.2, 34)) }
        }
        .seen(-52)
    }

    static func lunge(_ held: Held = .dumbbells) -> FigMove {
        .rep(out: 1.4, hold: 0.25, back: 1.3, rest: 0.3) { u in
            (held == .none ? stand : carrying).with { p in
                // The left foot stays; the right one steps back and down.
                let step = ramp(u, 0, 0.72), sink = ramp(u, 0.22, 1)
                p.hips = Vec(2.5 * sin(.pi * step), 95.2 - 37.5 * sink, 21 - 38 * step)
                p.lean = 9 * sink; p.chin = -4 * sink
                p.legL.at = Vec(9.5, 0, 18.5); p.legL.toeOut = 4
                p.legR.at = Vec(9.5, 9 * sin(.pi * step) + 1.2 * step, 18.5 - 84 * step); p.legR.toeOut = 4 * (1 - step); p.legR.heel = 52 * ramp(step, 0.1, 0.85)
                if held == .none {
                    p.arms.mode = .grip; p.arms.space = .pelvis; p.arms.at = Vec(20.5, 11.5, 6); p.arms.axis = Vec(-0.3, 0.35, 1); p.arms.toward = Vec(1, 0, -0.5); p.arms.wrist = 30; p.arms.fist = 0.75
                }
            }
        }
        .with { g in if held != .none { g.dumbbells() } }
        .seen(-56, swing: 18)
    }

    static func bulgarianSplitSquat(_ held: Held = .dumbbells) -> FigMove {
        .rep(out: 1.5, hold: 0.25, back: 1.2) { u in splitSquat(u, held) }
            .with { g in
                if held != .none { g.dumbbells() }
                crossBench(g, z: -67)
            }
            .seen(-58, swing: 18)
    }

    private static func splitSquat(_ u: Float, _ held: Held) -> FigPose {
        carrying.with { p in
            p.hips = Vec(2, mix(90, 57, u), mix(-8, -17, u))
            p.lean = mix(7, 17, u); p.chin = -8 * u
            p.legL.at = Vec(10, 0, 20); p.legL.toeOut = 5
            p.legR.at = Vec(9, 42, -70); p.legR.toeOut = 0; p.legR.heel = mix(44, 62, u); p.legR.knee = Vec(0, -0.7, 0.4)
            if held == .none {
                p.arms.mode = .grip; p.arms.space = .pelvis; p.arms.at = Vec(20.5, 14.5, 4); p.arms.axis = Vec(-0.3, 0.35, 1); p.arms.toward = Vec(1, 0, -0.5); p.arms.wrist = 30; p.arms.fist = 0.75
            }
        }
    }

    static func crossBench(_ g: FigGear, z: Float, top: Float = 42, wide: Float = 104) {
        g.plainPad(Vec(0, top - 3.4, z), Vec(wide, 6.8, 29))
        g.post(Vec(0, top - 9, z), Vec(wide * 0.86, 5, 7))
        for s in [Float(-1), 1] { g.post(Vec(s * wide * 0.34, (top - 9) / 2, z), Vec(6, top - 9, 6)); g.post(Vec(s * wide * 0.34, 2.2, z), Vec(6, 4.4, 42)) }
    }

    static let stepUp: FigMove = .rep(out: 1.5, hold: 0.35, back: 1.4, rest: 0.3) { u in
        carrying.with { p in
            // The left foot is on the box; pushing through it lifts the body and the right foot follows.
            let rise = ramp(u, 0.12, 0.9), follow = ramp(u, 0.22, 1)
            p.hips = Vec(4.5 * sin(.pi * min(1, u * 1.05)), mix(91, 129.2, rise), mix(-9, 21, ramp(u, 0, 0.75)))
            p.lean = 14 * (1 - rise) + 5 * sin(.pi * u); p.chin = -6
            p.legL.at = Vec(10, 34, 18.5); p.legL.toeOut = 5
            // It lifts clear of the edge before it goes over it.
            let up = ramp(follow, 0, 0.62)
            p.legR.at = Vec(10.5, 34 * up + 8.5 * sin(.pi * follow), mix(-16, 18.5, ramp(follow, 0.4, 1)) - 7 * sin(.pi * up)); p.legR.toeOut = 5
            p.legR.heel = 34 * sin(.pi * ramp(follow, 0, 0.9)) + 26 * ramp(u, 0.05, 0.25) * (1 - ramp(follow, 0, 0.3))
        }
    }
    .with { g in
        g.dumbbells()
        g.woodBox(Vec(0, 17, 27), Vec(58, 34, 44))
    }
    .seen(-54, swing: 18)

    // MARK: Leg machines

    static let legPress: FigMove = {
        let slope: Float = 45, back: Float = -58
        let d = Vec(0, sin(rad(slope)), cos(rad(slope)))
        let hips = Vec(0, 37, -34)
        func reach(_ u: Float) -> Float { mix(83.5, 57, u) }
        return FigMove.rep(out: 1.5, hold: 0.2, back: 1.2) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = back; p.bend = 6; p.chin = 14
                p.legs.at = hips + d * (reach(u) + 9.6); p.legs.at.x = 16
                p.legs.tip = -(180 - slope); p.legs.toeOut = 12; p.legs.knee = Vec(0.2, 0, 0)
                p.arms.mode = .grip; p.arms.at = Vec(29, 38, -18); p.arms.axis = Vec(0, 0.87, 0.5); p.arms.toward = Vec(0.6, -0.2, -1); p.arms.wrist = 6
            }
        }
        .with { g in
            // The seat and back rest.
            let u = Vec(0, cos(rad(back)), sin(rad(back))), n = Vec(0, -sin(rad(back)), cos(rad(back)))
            g.plainPad(hips + u * 26 - n * 12.0, Vec(46, 7, 84), turn: Quat(90 + back, about: Vec(1, 0, 0)))
            g.plainPad(hips - n * 11.6 - u * 14 + d * 3 + Vec(0, 4.1, -1), Vec(42, 7, 26), turn: Quat(-14, about: Vec(1, 0, 0)))
            g.strut(Vec(0, 3, -98), hips + u * 52 - n * 18, 6)
            g.post(Vec(0, 3, -44), Vec(52, 6, 112))
            for s in [Float(-1), 1] {
                // Rails the sled runs on, and the side handles.
                let r0 = Vec(s * 33, 14, -10), r1 = r0 + d * 128
                g.strut(r0, r1, 6)
                g.behind { g.post(Vec(s * 33, r1.y / 2, r1.z), Vec(6, r1.y, 6)) }
                g.post(Vec(s * 33, 3, 30), Vec(6, 6, 112))
                g.with(.accent) { g.rod(Vec(s * 29, 31, -22), Vec(s * 29, 45, -14), 1.5) }
                g.strut(Vec(s * 29, 31.5, -21.8), Vec(s * 32, 6, -24), 3)
            }
            // The sled: foot plate, frame and weights.
            g.moving({ st in .move(d * (((st.joint[Bone.side(0) + Bone.foot] + st.joint[Bone.side(1) + Bone.foot]) / 2 - hips).dot(d) + 9.6)) }) {
                let q = Quat(-slope, about: Vec(1, 0, 0))
                g.with(.frame) { g.box(hips + d * 1.6 + Vec(0, 6, -6) * 0.6, Vec(58, 52, 3.2), round: 1.4, turn: q) }
                g.post(hips + d * 15, Vec(72, 6, 6), turn: q); g.post(hips + d * 9, Vec(10, 8, 12), turn: q)
                for s in [Float(-1), 1] {
                    let hub = hips + d * 15 + Vec(s * 36, 0, 0)
                    g.with(.chrome) { g.rod(hub, hub + Vec(s * 17, 0, 0), 2.4) }
                    g.plate(hub + Vec(s * 5, 0, 0), along: Vec(s, 0, 0), 17, 4.4)
                    g.plate(hub + Vec(s * 10, 0, 0), along: Vec(s, 0, 0), 17, 4.4)
                }
            }
        }
        .seen(-52, swing: 14, pitch: 11)
    }()

    static let legExtension: FigMove = .rep(out: 1.1, hold: 0.45, back: 1.3, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 60, -20); p.lean = -12; p.chin = 6
            p.legs.mode = .angles; p.legs.hip = 82; p.legs.out = 3; p.legs.turn = 4; p.legs.bend = mix(94, 8, u); p.legs.point = mix(4, -6, u)
            p.arms.mode = .grip; p.arms.at = Vec(25.5, 51, -12); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.5, -0.1, -1); p.arms.wrist = 8
        }
    }
    .with { g in
        legChair(g)
        kneeLever(g, front: true)
    }
    .seen(-58, swing: 18)

    static let seatedLegCurl: FigMove = .rep(out: 1.1, hold: 0.4, back: 1.3, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 60, -20); p.lean = -14; p.chin = 6
            p.legs.mode = .angles; p.legs.hip = 80; p.legs.out = 3; p.legs.turn = 4; p.legs.bend = mix(8, 100, u); p.legs.point = -4
            p.arms.mode = .grip; p.arms.at = Vec(25.5, 51, -12); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.5, -0.1, -1); p.arms.wrist = 8
        }
    }
    .with { g in
        legChair(g)
        // The pad that holds the thighs down.
        g.roller(Vec(0, 76, 13), half: 21, 5)
        for s in [Float(-1), 1] { g.strut(Vec(s * 24, 40, 8), Vec(s * 24, 76, 13), 4) }
        kneeLever(g, front: false)
    }
    .seen(-58, swing: 18)

    /// The seat of the leg extension and seated leg curl machines.
    private static func legChair(_ g: FigGear) {
        let back = Quat(-12, about: Vec(1, 0, 0))
        g.plainPad(Vec(0, 46.6, -9), Vec(44, 7, 40))
        g.plainPad(Vec(0, 84, -38), Vec(40, 62, 7), turn: back)
        g.post(Vec(0, 40, -8), Vec(36, 5, 40)); g.post(Vec(0, 20, -10), Vec(8, 38, 8)); g.post(Vec(0, 2.5, -8), Vec(62, 5, 8)); g.post(Vec(0, 2.5, -34), Vec(8, 5, 58)); g.post(Vec(0, 2.5, -62), Vec(62, 5, 8))
        g.strut(Vec(0, 40, -26), Vec(0, 92, -44), 6)
        for s in [Float(-1), 1] { g.with(.accent) { g.rod(Vec(s * 25.5, 51, -20), Vec(s * 25.5, 51, -4), 1.5) }; g.strut(Vec(s * 25.5, 50, -19), Vec(s * 18, 40, -19), 3) }
    }

    /// The arm that turns with the shins, with its roller in front of the ankles or behind them.
    private static func kneeLever(_ g: FigGear, front: Bool) {
        let knee: (FigState) -> Vec = { st in (st.joint[Bone.side(0) + Bone.shin1] + st.joint[Bone.side(1) + Bone.shin1]) / 2 }
        let shin: (FigState) -> Mat4 = { st in
            let k = knee(st), a = (st.joint[Bone.side(0) + Bone.foot] + st.joint[Bone.side(1) + Bone.foot]) / 2
            let y = (k - a).unit
            return Mat4(Vec(1, 0, 0), y, Vec(1, 0, 0).cross(y), at: k)
        }
        g.moving(shin) {
            g.roller(Vec(0, -37, front ? 8.5 : -9.4), half: 21, 4.6)
            g.strut(Vec(27, 0, 0), Vec(27, -37, front ? 8.5 : -9.4), 4.5)
            g.with(.hub) { g.rod(Vec(24, 0, 0), Vec(30, 0, 0), 5.2, sides: 24) }
            g.with(.chrome) { g.rod(Vec(20, -37, front ? 9.6 : -9.4), Vec(28, -37, front ? 9.6 : -9.4), 1.6) }
        }
        g.post(Vec(27, 34, 18), Vec(5, 40, 8)); g.post(Vec(27, 2.5, 6), Vec(6, 5, 60))
    }

    static let lyingLegCurl: FigMove = .rep(out: 1.1, hold: 0.35, back: 1.4, rest: 0.3) { u in
        FigPose().with { p in
            p.hips = Vec(0, 62.0, 0); p.lean = 82; p.bend = -10; p.chin = -26
            p.legs.mode = .angles; p.legs.hip = 4; p.legs.out = 4; p.legs.turn = 0; p.legs.bend = mix(10, 118, u); p.legs.point = mix(10, 0, u)
            p.arms.mode = .grip; p.arms.at = Vec(24, 40, 52); p.arms.axis = Vec(0, 0.2, 1); p.arms.toward = Vec(1, 0, -0.4); p.arms.wrist = 4
        }
    }
    .with { g in
        g.plainPad(Vec(0, 44.4, 28), Vec(38, 7, 74)); g.plainPad(Vec(0, 43, -22), Vec(38, 7, 34), turn: Quat(-7, about: Vec(1, 0, 0)))
        g.post(Vec(0, 37, 6), Vec(8, 6, 92)); g.post(Vec(0, 18, 46), Vec(7, 34, 7)); g.post(Vec(0, 18, -26), Vec(7, 34, 7)); g.post(Vec(0, 2.5, 46), Vec(56, 5, 7)); g.post(Vec(0, 2.5, -26), Vec(56, 5, 7)); g.post(Vec(0, 2.5, 10), Vec(7, 5, 70))
        for s in [Float(-1), 1] { g.with(.accent) { g.rod(Vec(s * 24, 38, 44), Vec(s * 24, 41.6, 60), 1.5) }; g.strut(Vec(s * 24, 38, 46), Vec(s * 10, 37, 46), 3) }
        kneeLeverProne(g)
    }
    .seen(-66, swing: 16, pitch: 12)

    private static func kneeLeverProne(_ g: FigGear) {
        let shin: (FigState) -> Mat4 = { st in
            let k = (st.joint[Bone.side(0) + Bone.shin1] + st.joint[Bone.side(1) + Bone.shin1]) / 2
            let a = (st.joint[Bone.side(0) + Bone.foot] + st.joint[Bone.side(1) + Bone.foot]) / 2, y = (k - a).unit
            return Mat4(Vec(1, 0, 0), y, Vec(1, 0, 0).cross(y), at: k)
        }
        g.moving(shin) {
            g.roller(Vec(0, -37, -9.4), half: 21, 4.6)
            g.strut(Vec(27, 0, 0), Vec(27, -37, -9.4), 4.5)
            g.with(.hub) { g.rod(Vec(24, 0, 0), Vec(30, 0, 0), 5.2, sides: 24) }
            g.with(.chrome) { g.rod(Vec(20, -37, -9.4), Vec(28, -37, -9.4), 1.6) }
        }
        g.post(Vec(27, 28, -42), Vec(5, 52, 7)); g.post(Vec(27, 2.5, -34), Vec(6, 5, 40)); g.post(Vec(14, 2.5, -26), Vec(30, 5, 7))
    }
}
