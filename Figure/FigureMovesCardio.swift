import Foundation

// Jumps, conditioning and cardio machines.

extension FigMoves {
    // MARK: Jumping

    /// A body bouncing on the spot, `s` seconds after the middle of a contact with the floor: how deep it sinks, how
    /// high it flies (falling like anything falls) and how far the heels are lifted.
    private static func bounce(_ s: Float, floor c: Float, air a: Float) -> (sink: Float, fly: Float, heel: Float) {
        let whole = c + a, t = s - whole * (s / whole).rounded(), depth = 490.5 * a * c / .pi
        if abs(t) < c / 2 {
            let k = cos(.pi * t / c)
            return (depth * k, 0, mix(34, 9, k))
        }
        let up = abs(t) - c / 2
        return (0, 490.5 * up * (a - up), 34)
    }

    static let jumpingJack: FigMove = {
        let half: Float = 0.46, air: Float = 0.16
        return FigMove.cycle(seconds: half * 2) { t in
            FigPose().with { p in
                let b = bounce(t * half * 2, floor: half - air, air: air)
                // The feet travel only while they're in the air; the arms swing the whole time.
                let open = ramp(t, 0.16, 0.34) * (1 - ramp(t, 0.66, 0.84)), swing = 0.5 - 0.5 * cos(2 * .pi * t)
                p.hips = Vec(0, mix(101, 96.8, open) - b.sink + b.fly, 0); p.lean = 2 + b.sink * 0.35; p.chin = -b.sink * 0.3
                p.legs.at = Vec(mix(8, 36, open), b.fly, -2.5); p.legs.heel = 34 - (34 - b.heel) * 1.2; p.legs.toeOut = mix(6, 14, open); p.legs.knee = Vec(0.12 * open, 0, 0)
                p.arms.raise = mix(14, 160, swing); p.arms.plane = 86; p.arms.elbow = 12; p.arms.toward = Vec(0, swing, 1 - swing); p.arms.turn = mix(6, 30, swing); p.arms.fist = 0.3; p.arms.wrist = 0
            }
        }
        .seen(-20, swing: 20, pitch: 7)
    }()

    static let jumpRope: FigMove = {
        let turn: Float = 0.52, air: Float = 0.2, hand = Vec(29, 94, 9)
        return FigMove.cycle(seconds: turn) { t in
            FigPose().with { p in
                let b = bounce(t * turn, floor: turn - air, air: air)
                p.hips = Vec(0, 99.6 - b.sink * 0.8 + b.fly, 0); p.lean = 1.5 + b.sink * 0.25; p.chin = -1
                p.legs.at = Vec(6.5, b.fly, -2.5); p.legs.heel = mix(34, b.heel, 0.55); p.legs.toeOut = 5
                p.arms.mode = .grip; p.arms.at = hand; p.arms.axis = Vec(1, 0.12, 0.35); p.arms.toward = Vec(0.5, -0.4, -1); p.arms.wrist = 4
            }
        }
        .with { g in
            for s in [Float(-1), 1] { g.with(.accent) { g.rod(hand * Vec(s, 1, 1) - Vec(s * 5, 0.6, 1.8), hand * Vec(s, 1, 1) + Vec(s * 9, 1.1, 3.2), 1.5, sides: 16) } }
            // The rope goes round once a jump: in front on the way down, under the feet in the middle of the flight.
            let r = hand.y + 0.2, ends = Vec(38, 0, 0)
            g.moving({ st in Mat4(Quat(st.phase * 360, about: Vec(1, 0, 0)), at: Vec(0, hand.y + 1, hand.z + 3)) }) {
                g.with(.cable) {
                    g.tube((0...26).map { i in
                        let a = Float(i) / 26 * .pi
                        return Vec(cos(a) * mix(ends.x, 44, sin(a) * sin(a)), pow(max(0, sin(a)), 0.72) * r, 0)
                    }, 0.55, bend: 3)
                }
            }
        }
        .seen(-36, swing: 20, pitch: 6)
    }()

    /// Down into a squat and straight up off the floor, again and again.
    static let jumpSquat: FigMove = {
        let air: Float = 0.44, push: Float = 0.42, land: Float = 0.5, wait: Float = 0.24, low: Float = 54, off: Float = 100.5
        return FigMove(seconds: wait + push + air + land) { t in
            FigPose().with { p in
                let v = 490.5 * air, drop = off - low
                // `open`: 0 at the bottom, 1 when the feet leave the floor.
                var y = low, open: Float = 0, fly: Float = 0
                func arc(_ s: Float, _ d: Float) -> Float { let k = min(1, max(0, s / d)), a = v * d / drop; return (3 - a) * k * k + (a - 2) * k * k * k }
                if t < wait { open = 0 } else if t < wait + push { open = arc(t - wait, push) } else if t < wait + push + air {
                    let s = t - wait - push
                    open = 1; fly = 490.5 * s * (air - s)
                } else { open = arc(wait + push + air + land - t, land) }
                y = low + drop * open + fly
                let straight = ramp(open, 0, 1), heel = 36 * ramp(open, 0.62, 1), sail = min(1, fly / 14)
                p.hips = Vec(0, y, mix(-17, 0, straight)); p.lean = mix(38, 1, straight); p.chin = mix(-18, 0, straight); p.bend = 2 * (1 - straight)
                p.legs.at = Vec(15, fly * 0.97, -2.5); p.legs.heel = heel; p.legs.tip = 10 * sail; p.legs.toeOut = 14; p.legs.knee = Vec(0.12, 0, 0)
                aim(&p.arms, forward: mix(-34, 64, straight) + 22 * sail, out: 18); p.arms.elbow = 26; p.arms.toward = Vec(-0.1, 0.3, 1); p.arms.turn = 6; p.arms.fist = 0.5
            }
        }
        .seen(-56, swing: 20, pitch: 7)
    }()

    /// One knee after the other up to hip height, on the spot.
    static let highKnees: FigMove = .cycle(seconds: 0.86) { t in
        FigPose().with { p in
            let c = cos(2 * .pi * t)
            p.hips = Vec(-1.6 * c, 95.6 + 2.2 * cos(4 * .pi * t), 0); p.lean = 1; p.chin = -2; p.tilt = 2.5 * c; p.turn = 5 * c; p.twist = -10 * c; p.look = 5 * c
            func leg(_ l: inout FigLeg, _ s: Float) {
                // Up for a little more than half the time.
                let k = ramp(s, 0.02, 0.3) * (1 - ramp(s, 0.3, 0.58)), off = ramp(s, 0, 0.07) * (1 - ramp(s, 0.53, 0.6))
                let ankle = mix3(Vec(8, 17.3, 0.5), Vec(9, 37, 2), Vec(9.5, 57, 22), k), heel = mix(38, 30, ramp(k, 0, 0.3)) * (1 - 0.35 * ramp(s, 0.62, 0.8) * (1 - ramp(s, 0.8, 1)))
                foot(&l, ankle: ankle, tip: 14 * k * off, heel: heel * (1 - k)); l.toeOut = 0; l.knee = Vec(0, 0, 1)
            }
            var s = t + 0.21; if s >= 1 { s -= 1 }
            var r = t + 0.71; if r >= 1 { r -= 1 }
            leg(&p.legL, s); leg(&p.legR, r)
            func swing(_ a: inout FigArm, _ k: Float) { aim(&a, forward: 12 + 32 * k, out: 13); a.elbow = 112 - 2 * k; a.fist = 0.6; a.toward = Vec(-0.16, 0, 1); a.turn = 6; a.wrist = 2 }
            swing(&p.armL, -c); swing(&p.armR, c)
        }
    }
    .seen(-50, swing: 22, pitch: 7)

    /// Hands down, feet back to a plank, feet in again and a jump.
    static let burpee: FigMove = {
        let floor = Vec(24, 0, 50), back = toes(74), y: Float = 58.4
        let ankle = Vec(0, back.y, floor.z - 4 - (130.9 * 130.9 - (y - back.y) * (y - back.y)).squareRoot())
        func hands(_ p: inout FigPose, _ at: Vec, fingers: Vec, palm: Vec, elbow: Vec) {
            p.arms = FigArm(); p.arms.mode = .flat; p.arms.at = at; p.arms.axis = fingers; p.arms.palm = palm; p.arms.toward = elbow
            p.arms.fist = at.y < 1 ? 0.05 : 0.4
        }
        let stand = FigPose().with { p in
            p.hips = Vec(0, 95.2, 0)
            hands(&p, Vec(27, 83, 4), fingers: Vec(0, -1, 0.1), palm: Vec(-1, 0, 0), elbow: Vec(0.6, 0, -1))
        }
        let crouch = FigPose().with { p in
            // The back rounds, so that the hips don't have to fold further than hips can.
            p.hips = Vec(0, 50.5, 11); p.lean = 63; p.bend = 34; p.chin = -20
            hands(&p, floor, fingers: Vec(0.12, 0, 1), palm: Vec(0, -1, 0), elbow: Vec(0.75, -0.9, -0.6))
        }
        let plank = crouch.with { p in
            (p.hips, p.lean) = Self.plank(shoulderY: y, shoulderZ: floor.z - 4, ankle: ankle); p.bend = 1; p.chin = -14
        }
        let hop = crouch.with { p in p.hips = (crouch.hips + plank.hips) / 2 + Vec(0, 6, 0); p.lean = 74; p.bend = 18 }
        let off = stand.with { p in
            p.hips = Vec(0, 100.6, 2); p.lean = 2
            hands(&p, Vec(25, 158, 34), fingers: Vec(0, 1, 0.5), palm: Vec(-1, 0, 0), elbow: Vec(0.8, -0.6, 0))
        }
        let top = stand.with { p in
            p.hips = Vec(0, 120, 1); p.lean = 0; p.bend = -3; p.chin = -6
            hands(&p, Vec(21, 220, 6), fingers: Vec(0, 1, 0), palm: Vec(-1, 0, 0), elbow: Vec(1, 0, 0.4))
        }
        let down = stand.with { p in
            p.hips = Vec(0, 99, 0); p.lean = 6
            hands(&p, Vec(30, 136, 38), fingers: Vec(0, 0.4, 1), palm: Vec(-1, 0, 0), elbow: Vec(0.8, -0.7, -0.2))
        }
        let soft = stand.with { p in
            p.hips = Vec(0, 84, -9); p.lean = 18; p.chin = -8
            hands(&p, Vec(28, 92, 32), fingers: Vec(0, -0.3, 1), palm: Vec(-1, 0, 0), elbow: Vec(0.6, -0.4, -1))
        }
        let fold = crouch.with { p in
            p.hips = Vec(0, 76, -13); p.lean = 44; p.bend = 12; p.chin = -14
            hands(&p, Vec(31, 52, 38), fingers: Vec(0.05, -0.5, 1), palm: Vec(-0.5, -0.9, 0), elbow: Vec(0.75, -0.5, -0.8))
        }
        let body = FigMove.steps([(0, stand, false), (0.55, fold, true), (1.0, crouch, false), (1.27, hop, true), (1.6, plank, false), (2.0, plank, false), (2.33, hop, true), (2.66, crouch, false),
                              (3.22, off, true), (3.42, top, true), (3.63, down, true), (3.95, soft, false), (4.5, stand, false)], seconds: 4.75)
        // The feet hop back, hop in again and leave the floor for the jump.
        let far = ankle.z - toes(74).z - 13.68, near: Float = -2.5, half = (far + near) / 2
        let feet: [Footfall] = [(0, 0, near, 0, 0), (0.5, 0, near, 0, 0), (1.0, 0, near, 50, 0), (1.05, 0, near, 52, 0), (1.3, 9, half, 44, 16), (1.58, 0, far, 74, 0),
                                (2.04, 0, far, 74, 0), (2.32, 9, half, 44, 16), (2.6, 0, near, 50, 0), (2.7, 0, near, 48, 0), (3.02, 0, near, 14, 0), (3.22, 0, near, 38, 0),
                                (3.42, 0, near, 28, 12), (3.63, 0, near, 34, 0), (3.9, 0, near, 0, 0), (4.75, 0, near, 0, 0)]
        return FigMove(seconds: 4.75) { t in
            body.pose(t).with { p in
                // Feet and knees come closer between the arms.
                walk(&p.legL, mix(11, 8.5, ramp(t, 0.3, 0.95) * (1 - ramp(t, 2.7, 3.2))), feet, t)
                p.legL.knee = mix(Vec(0.05, 0, 0), Vec(0, -1.6, 0), (near - p.legL.at.z) / (near - far))
                // In the jump they hang from the hips.
                p.legL.at.y = max(p.legL.at.y, p.hips.y - 99.9); p.legR = p.legL
            }
        }
            .seen(-66, swing: 18, pitch: 8)
    }()

    /// Values at moments, joined by a curve that never swings past them: a foot on the floor stays on the floor.
    private static func track(_ keys: [(Float, Float)], _ t: Float) -> Float {
        guard let i = keys.lastIndex(where: { $0.0 <= t }), i + 1 < keys.count else { return t < keys[0].0 ? keys[0].1 : keys[keys.count - 1].1 }
        func rise(_ k: Int) -> Float { (keys[k + 1].1 - keys[k].1) / max(0.001, keys[k + 1].0 - keys[k].0) }
        func slope(_ k: Int) -> Float {
            guard k > 0, k + 1 < keys.count else { return 0 }
            let a = rise(k - 1), b = rise(k)
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        let h = keys[i + 1].0 - keys[i].0, u = (t - keys[i].0) / max(0.001, h), u2 = u * u, u3 = u2 * u
        let ends = keys[i].1 * (2 * u3 - 3 * u2 + 1) + keys[i + 1].1 * (3 * u2 - 2 * u3)
        return ends + (slope(i) * (u3 - 2 * u2 + u) + slope(i + 1) * (u3 - u2)) * h
    }

    /// Where a foot is at a moment: the spot under the ankle, how far the heel is lifted and the whole foot tipped.
    private typealias Footfall = (t: Float, y: Float, z: Float, heel: Float, tip: Float)
    private static func walk(_ l: inout FigLeg, _ x: Float, _ k: [Footfall], _ t: Float) {
        l.at = Vec(x, track(k.map { ($0.t, $0.y) }, t), track(k.map { ($0.t, $0.z) }, t))
        l.heel = track(k.map { ($0.t, $0.heel) }, t); l.tip = track(k.map { ($0.t, $0.tip) }, t); l.toeOut = 4; l.knee = Vec(0.1, 0, 0.4)
    }

    /// Up onto a box with both feet, then back down one foot at a time.
    static let boxJump: FigMove = {
        let top: Float = 40
        func pose(_ hips: Vec, lean: Float, arms: Float, chin: Float = -4) -> FigPose {
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.chin = chin
                aim(&p.arms, forward: arms, out: 17); p.arms.elbow = 30; p.arms.toward = Vec(-0.1, 0.3, 1); p.arms.turn = 6; p.arms.fist = 0.5
            }
        }
        let stand = pose(Vec(0, 95.2, -3.5), lean: 0, arms: 6), tall = pose(Vec(0, top + 95.2, 44.5), lean: 0, arms: 6)
        let body = FigMove.steps([
            (0, stand, false), (0.62, pose(Vec(0, 70, -20), lean: 40, arms: -40, chin: -22), false),
            (0.98, pose(Vec(0, 99.6, 4), lean: 14, arms: 52), true), (1.2, pose(Vec(0, 121, 22), lean: 24, arms: 82, chin: -14), true),
            (1.4, pose(Vec(0, top + 74, 34), lean: 32, arms: 66, chin: -16), true), (1.62, pose(Vec(0, top + 66, 27), lean: 38, arms: 52, chin: -20), false),
            (2.2, tall, false), (2.5, tall, false),
            // Stepping down backwards, the right foot first.
            (3.0, pose(Vec(5, top + 86, 32), lean: 18, arms: 20, chin: -16), true), (3.55, pose(Vec(-1, 94, 9), lean: 22, arms: 26, chin: -20), true),
            (3.95, pose(Vec(-7, 91.5, -3), lean: 12, arms: 18, chin: -12), true), (4.65, stand, false)], seconds: 5)
        let up: [Footfall] = [(0, 0, -6, 0, 0), (0.72, 0, -6, 0, 0), (0.99, 0, -6, 40, 0), (1.18, top + 15, 9, 12, 14), (1.4, top, 42, 0, 0)]
        let right: [Footfall] = up + [(2.5, top, 42, 0, 0), (2.62, top, 42, 14, 0), (2.95, top + 13, 14, 22, 8), (3.18, top - 6, -13, 24, 12), (3.52, 0, -19.5, 36, 0), (3.78, 0, -19.5, 0, 0), (4.1, 0, -19.5, 0, 0), (4.35, 4, -13, 10, 0), (4.62, 0, -6, 0, 0)]
        let left: [Footfall] = up + [(3.5, top, 42, 0, 0), (3.66, top, 42, 20, 0), (3.92, top + 11, 13, 18, 8), (4.12, top - 10, -9, 22, 12), (4.45, 0, -6, 24, 0), (4.62, 0, -6, 0, 0)]
        return FigMove(seconds: 5) { t in body.pose(t).with { p in walk(&p.legL, 12, left, t); walk(&p.legR, 12, right, t) } }
            .with { g in g.woodBox(Vec(0, top / 2, 50), Vec(62, top, 52)) }
            .seen(-62, swing: 18, pitch: 8)
    }()

    // MARK: Machines

    static let bike: FigMove = {
        let hub = Vec(0, 30, 10), crank: Float = 16.5
        func pedal(_ a: Float) -> Vec { hub + Vec(0, cos(rad(a)), sin(rad(a))) * crank }
        return FigMove.cycle(seconds: 0.92) { t in
            FigPose().with { p in
                let a = 360 * t, s = sin(2 * .pi * t)
                p.hips = Vec(0.8 * s, 104.5, -15); p.lean = 30; p.bend = 7; p.chin = -24; p.tilt = 1.6 * s
                func leg(_ l: inout FigLeg, _ a: Float) {
                    // Heel a little low on the way down, a little high on the way up.
                    let tip = 10 - 9 * sin(rad(a))
                    l.tip = tip; l.toeOut = 2; l.at = pedal(a) + Vec(12.5, 1.4, 0) - Quat(tip, about: Vec(1, 0, 0)) * Vec(0, 0, 13.68)
                }
                leg(&p.legL, a); leg(&p.legR, a + 180)
                p.arms.mode = .grip; p.arms.at = Vec(20, 115.9, 46); p.arms.axis = Vec(0.29, -0.37, 0.88); p.arms.toward = Vec(0.7, -1, -0.3); p.arms.wrist = 8
            }
        }
        .with { g in
            // Base, body with the flywheel, saddle and handlebar.
            g.post(Vec(0, 3, -34), Vec(50, 6, 8)); g.post(Vec(0, 3, 58), Vec(50, 6, 8)); g.post(Vec(0, 7, 12), Vec(8, 6, 88))
            g.box(Vec(0, 30, 14), Vec(9, 40, 46), round: 4)
            g.with(.rubber) { g.rod(Vec(-3.2, 32, 42), Vec(3.2, 32, 42), 23, sides: 48) }
            g.with(.hub) { g.rod(Vec(-3.8, 32, 42), Vec(3.8, 32, 42), 5, sides: 28); g.rod(hub - Vec(7.2, 0, 0), hub + Vec(7.2, 0, 0), 3.4, sides: 24) }
            g.strut(Vec(0, 46, 0), Vec(0, 89.6, -22), 5.5); g.strut(Vec(0, 44, 26), Vec(0, 108, 41), 5.5)
            g.with(.pad) { g.box(Vec(0, 92, -27), Vec(15, 5.5, 13), round: 2.6); g.box(Vec(0, 91.6, -15), Vec(3.6, 4, 16), round: 1.8) }
            g.with(.accent) { g.tube([Vec(-22, 113.4, 52), Vec(-18, 118.4, 40), Vec(0, 110, 40), Vec(18, 118.4, 40), Vec(22, 113.4, 52)], 1.6, bend: 4) }
            g.box(Vec(0, 124, 48), Vec(20, 13, 3), round: 1.4, turn: Quat(-28, about: Vec(1, 0, 0))); g.strut(Vec(0, 109, 41), Vec(0, 120, 47), 3)
            for s in 0..<2 {
                let x: Float = s == 0 ? 1 : -1, add: Float = s == 0 ? 0 : 180
                g.moving({ st in .along(pedal(st.phase * 360 + add) - hub, at: hub + Vec(x * 7.6, 0, 0)) }) { g.with(.chrome) { g.box(Vec(crank / 2, 0, 0), Vec(crank + 3, 3, 1.8), round: 0.8) } }
                g.moving({ st in let a = st.phase * 360 + add; return Mat4(Quat(10 - 9 * sin(rad(a)), about: Vec(1, 0, 0)), at: pedal(a) + Vec(x * 13.4, 0, 0)) }) { g.with(.rubber) { g.box(Vec(0, 0, 0), Vec(9.4, 2.4, 9), round: 0.8) } }
            }
        }
        .seen(-62, swing: 20, pitch: 8)
    }()

    /// Legs, then back, then arms; and the same in reverse on the way forward.
    static let rower: FigMove = {
        let foot = Vec(13.5, 16, 62), tilt: Float = -42, seatTop: Float = 37
        return FigMove.cycle(seconds: 2.5) { t in
            FigPose().with { p in
                // The drive takes a good third of the time.
                let legs = ramp(t, 0.04, 0.3) * (1 - ramp(t, 0.62, 0.98)), swing = ramp(t, 0.18, 0.38) * (1 - ramp(t, 0.5, 0.72)), pull = ramp(t, 0.24, 0.42) * (1 - ramp(t, 0.44, 0.6))
                p.hips = Vec(0, seatTop + 8.6, mix(18, -26, legs)); p.lean = mix(4, -19, swing); p.bend = mix(31, 5, swing); p.chin = mix(-16, 2, swing)
                p.legs.at = foot; p.legs.tip = tilt; p.legs.toeOut = 2; p.legs.knee = Vec(0.12, 1, 0); p.legs.heel = 16 * (1 - legs)
                // Straight arms until the back has opened.
                let s = p.hips + spine(p.lean, p.bend), far = Vec(0, 68, s.z + (64 * 64 - (s.y - 68) * (s.y - 68)).squareRoot()), near = trunk(p.hips, p.lean, up: 25, out: 20)
                onBar(&p, 19, mix(far, near, pull), elbows: Vec(0.45, -0.8, -0.8), wrist: 2); p.arms.straight = lock(pull)
            }
        }
        .with { g in
            // Rail, front with the fan, foot plates and the sliding seat.
            g.with(.rail) { g.box(Vec(0, 29, 14), Vec(7, 6, 186), round: 1.4) }
            g.post(Vec(0, 13.5, -72), Vec(6, 27, 6)); g.post(Vec(0, 2.2, -72), Vec(48, 4.4, 7)); g.post(Vec(0, 2.2, 130), Vec(52, 4.4, 8)); g.post(Vec(0, 16, 126), Vec(7, 28, 7))
            g.with(.rubber) { g.rod(Vec(-7, 38, 134), Vec(7, 38, 134), 25, sides: 54) }
            g.with(.hub) { g.rod(Vec(-7.8, 38, 134), Vec(7.8, 38, 134), 7, sides: 30) }
            g.strut(Vec(0, 58, 126), Vec(0, 104, 122), 4); g.box(Vec(0, 108, 120), Vec(17, 12, 3), round: 1.2, turn: Quat(-12, about: Vec(1, 0, 0)))
            let lay = Quat(tilt, about: Vec(1, 0, 0))
            for s in [Float(-1), 1] { g.post(foot * Vec(s, 1, 1) + lay * Vec(0, -1.3, 6), Vec(12, 2.2, 31), turn: lay) }
            g.with(.pad) { g.moving({ st in .move(Vec(0, 0, (st.joint[Bone.side(0) + Bone.thigh1].z + st.joint[Bone.side(1) + Bone.thigh1].z) / 2)) }) { g.box(Vec(0, seatTop - 2, -3), Vec(28, 4, 22), round: 1.8) } }
            g.shortBar(half: 25)
            g.cable(from: Vec(0, 61, 126), to: { st in (st.grip[0] + st.grip[1]) / 2 })
        }
        .seen(-68, swing: 18, pitch: 9)
    }()

    // MARK: Push-up and press variants

    /// From the knees.
    static let kneePushUp: FigMove = .rep(out: 1.2, hold: 0.2, back: 0.9, rest: 0.3) { u in
        FigPose().with { p in
            let knee: Float = 6.1, y = mix(57.2, 29, u), far: Float = 87.1
            let z = (far * far - (y - knee) * (y - knee)).squareRoot(), d = Vec(0, y - knee, z).unit
            p.hips = Vec(0, knee + 1.4 * u, 0) + d * 41.9; p.lean = deg(atan2(d.z, d.y)) - 3.2; p.bend = 1; p.chin = -14
            // The shins are lifted a little behind.
            foot(&p.legs, ankle: Vec(9, 21, -41.5), tip: 158); p.legs.toeOut = 0; p.legs.knee = Vec(0, -1, 3)
            p.arms.mode = .flat; p.arms.at = Vec(27, 0, 76); p.arms.axis = Vec(0.12, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.toward = Vec(0.75, -0.9, -0.6); p.arms.fist = 0
        }
    }
    .with { $0.floorMat(from: -30, to: 34) }
    .seen(-60, swing: 20, pitch: 12)

    static func declineBench(_ held: Held = .barbell) -> FigMove {
        .rep(out: 1.4, hold: 0.25, back: 1.1) { u in
            FigPose().with { p in
                p.hips = Vec(0, 60, -4); p.lean = -110; p.chin = -6
                p.legs.at = Vec(9, 36, 46); p.legs.tip = 16; p.legs.toeOut = 4; p.legs.knee = Vec(0.1, 1, 0)
                let y = mix(108, 70, u), z = mix3(-47, -43, -34, u)
                if held == .barbell { onBar(&p, 32, Vec(0, y, z), elbows: Vec(1, -0.75, -0.5), wrist: 6) } else {
                    p.arms.mode = .grip; p.arms.at = Vec(mix3(15.5, 27, 35.5, u), y, z); p.arms.axis = Vec(-1, 0, -0.32); p.arms.toward = Vec(1, -0.7, -0.5); p.arms.wrist = 6
                }
                p.arms.straight = lock(u)
            }
        }
        .with { g in
            declineBoard(g)
            if held == .barbell { g.barbell(); g.uprights(z: -74, height: 108, hook: 95) } else { g.dumbbells(size: 6.4, head: 7) }
        }
        .seen(-52, swing: 20, pitch: 13)
    }
}
