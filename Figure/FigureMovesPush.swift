import Foundation

extension FigMoves {
    // MARK: Bench pressing

    /// Lying on a bench whose top is at `top`: the hips, with the seat and shoulder blades resting on it.
    static let benchTop: Float = 44
    static let lying = FigPose().with {
        $0.hips = Vec(0, 52.0, 0); $0.lean = -87; $0.bend = -7; $0.chin = -4
        $0.legs.at = Vec(25, 0, 33); $0.legs.toeOut = 14; $0.legs.knee = Vec(0.35, 0.9, 0)
    }

    static func benchPress(_ held: Held = .barbell, close: Bool = false) -> FigMove {
        .rep(out: 1.4, hold: 0.25, back: 1.1) { u in
            lying.with { p in
                // Starts over the shoulders, comes down and forward to the lower chest, and drifts back on the way up.
                let y = mix(114.5, 70.2, u), z = mix3(-43.5, -39.5, close ? -30.5 : -32, u)
                if held == .barbell {
                    onBar(&p, close ? 19 : 32, Vec(0, y, z), elbows: close ? Vec(0.35, -1, -0.45) : Vec(1, -0.75, -0.5), wrist: 6)
                } else {
                    p.arms.mode = .grip; p.arms.at = Vec(mix3(15.5, 27, 35.5, u), mix(114, 71, u), z - 1); p.arms.axis = Vec(-1, 0, -0.32)
                    p.arms.toward = Vec(1, -0.7, -0.5); p.arms.wrist = 6
                }
                p.arms.straight = lock(u)
            }
        }
        .with { g in
            g.flatBench(top: benchTop, from: -82, to: 13)
            if held == .barbell {
                g.barbell()
                g.uprights(z: -68, height: 116, hook: 103)
            } else { g.dumbbells(size: 6.4, head: 7) }
        }
        .seen(-50, swing: 20, pitch: 13)
    }

    static let chestFly: FigMove = .rep(out: 1.7, hold: 0.25, back: 1.4) { u in
        lying.with { p in
            // One wide arc: the elbows keep the same soft bend all the way.
            p.arms.raise = 90 - 4 * u; p.arms.plane = mix(4, 88, u); p.arms.elbow = mix(20, 30, u); p.arms.toward = Vec(mix(-1, -0.6, u), 0.15, mix(0.3, 1, u))
            p.arms.turn = 4; p.arms.fist = 1; p.arms.wrist = 4
        }
    }
    .with { g in g.flatBench(top: benchTop, from: -82, to: 13); g.dumbbells() }
    .seen(-36, swing: 22, pitch: 16)

    static func inclinePress(_ held: Held = .dumbbells, machine: Bool = false) -> FigMove {
        let lean: Float = -56, hips = Vec(0, 55, 0)
        let u0 = trunk(Vec(), lean, up: 1, out: 0), n0 = trunk(Vec(), lean, up: 0, out: 1)
        return FigMove.rep(out: 1.4, hold: 0.25, back: 1.1) { u in
            FigPose().with { p in
                p.hips = hips; p.lean = lean; p.bend = -3; p.chin = 6
                p.legs.at = Vec(23, 0, 39); p.legs.toeOut = 14; p.legs.knee = Vec(0.3, 0.6, 0)
                let s = shoulder(hips, lean), chest = hips + u0 * 38 + n0 * 17.6
                if held == .barbell {
                    onBar(&p, 31, mix3(Vec(0, s.y + 60.5, s.z + 2), Vec(0, s.y + 34, s.z + 7), chest, u), elbows: Vec(1, -0.7, -0.45), wrist: 6)
                } else {
                    p.arms.mode = .grip; p.arms.at = mix3(Vec(15.5, s.y + 60.5, s.z + 1), Vec(28, s.y + 33, s.z + 5), Vec(36, chest.y + 1, chest.z + 0.5), u)
                    p.arms.axis = Vec(-1, 0, -0.25); p.arms.toward = Vec(1, -0.7, -0.5); p.arms.wrist = 6
                }
                p.arms.straight = lock(u)
            }
        }
        .with { g in
            g.inclineBench(angle: 90 + lean, hinge: hips - u0 * 8 - n0 * 7.9, back: 82, seat: 36, seatTilt: 9)
            if held == .barbell { g.barbell(); g.uprights(z: -72, height: 146, hook: 132) } else { g.dumbbells(size: 6.4, head: 7) }
        }
        .seen(-52, swing: 20, pitch: 10)
    }

    static let floorPress: FigMove = .rep(out: 1.3, hold: 0.3, back: 1.0) { u in
        FigPose().with { p in
            p.hips = Vec(0, 8.4, 0); p.lean = -90; p.chin = -13
            p.legs.at = Vec(17, 0, 36); p.legs.toeOut = 10; p.legs.knee = Vec(0.1, 0.9, 0)
            onBar(&p, 31, Vec(0, mix(72, 37, u), mix3(-43, -40, -36, u)), elbows: Vec(1, -0.8, -0.3), wrist: 4)
            p.arms.straight = lock(u)
        }
    }
    .with { g in g.floorMat(from: -84, to: 52); g.barbell() }
    .seen(-44, swing: 18, pitch: 14)

    static let pullover: FigMove = .rep(out: 1.7, hold: 0.3, back: 1.5) { u in
        lying.with { p in
            p.bend = -7 - 3 * u
            // The weight travels in an arc from over the chest to behind the head, elbows softly bent, and keeps
            // hanging nearly straight down.
            let a = rad(mix(2, 88, u)), b = rad(mix(-12, 26, u)), up = Vec(0, cos(b), -sin(b)), over = Vec(0, -sin(b), -cos(b))
            p.arms.mode = .flat; p.arms.at = Vec(6.3, 55.5, -45) + Vec(0, cos(a), -sin(a)) * mix(55.7, 64, u); p.arms.palm = up; p.arms.axis = over + Vec(-0.16, 0, 0)
            p.arms.toward = Vec(1, 0.25, 0.55); p.arms.fist = 0.22
        }
    }
    .with { g in
        g.flatBench(top: benchTop, from: -62, to: 13)
        // The top head lies on both palms and the rest hangs between the wrists.
        g.uprightDumbbell { st in
            let up = (st.gripPalm[0] + st.gripPalm[1]).unit
            let palms = (st.rest[0] + st.rest[1]) / 2
            return .along(up, at: palms - up * 6.9, up: Vec(1, 0, 0))
        }
    }
    .seen(-62, swing: 18, pitch: 11)

    /// Sitting upright in a pressing machine.
    static func seat(_ g: FigGear, hips: Vec, lean: Float, low: Float = 0) {
        let u = trunk(Vec(), lean, up: 1, out: 0), n = trunk(Vec(), lean, up: 0, out: 1)
        g.plainPad(hips + Vec(0, -13.2, 12), Vec(40, 7, 40))
        g.plainPad(hips + u * 34 - n * 12.0, Vec(34, 74, 7), turn: Quat(lean, about: Vec(1, 0, 0)))
        g.post(Vec(0, (hips.y - 17) / 2, hips.z + 6), Vec(9, hips.y - 17, 9)); g.post(Vec(0, 2.5, hips.z + 6), Vec(50, 5, 8)); g.post(Vec(0, 2.5, hips.z - 22), Vec(8, 5, 60))
        g.post(Vec(0, hips.y - 22, hips.z - 10), Vec(9, 5, 34)); g.strut(Vec(0, hips.y - 23, hips.z - 24), hips + u * 60 - n * 19, 6)
    }

    static let machineChestPress: FigMove = .rep(out: 1.2, hold: 0.35, back: 1.3, rest: 0.25) { u in
        FigPose().with { p in
            p.hips = Vec(0, 57, -10); p.lean = -7; p.bend = -2; p.chin = 4
            p.legs.at = Vec(18, 0, 30); p.legs.toeOut = 10
            p.arms.mode = .grip; p.arms.at = mix3(Vec(33, 88.5, 9.5), Vec(29.5, 90, 28), Vec(24, 91, 44), u); p.arms.axis = Vec(-1, 0.1, 0); p.arms.toward = Vec(1, -0.45, -0.6); p.arms.wrist = 6
            p.arms.straight = lock(1 - u)
        }
    }
    .with { g in
        seat(g, hips: Vec(0, 57, -10), lean: -7)
        leverMachine(g, pivot: Vec(42, 152, -30), top: true)
    }
    .seen(-50, swing: 20)

    /// Handles on two arms that swing from a pivot, moved by the hands.
    static func leverMachine(_ g: FigGear, pivot: Vec, top: Bool) {
        for s in 0..<2 {
            let f: Float = s == 0 ? 1 : -1, hub = Vec(pivot.x * f, pivot.y, pivot.z)
            g.moving({ st in .along(st.gripAxis[s], at: st.grip[s]) }) { g.with(.accent) { g.rod(Vec(-7, 0, 0), Vec(7, 0, 0), 1.6, sides: 18) } }
            // The arm runs beside the elbow to the outer end of the handle.
            g.moving({ st in .span(hub, st.grip[s] - st.gripAxis[s] * 8.5) }) { g.rod(Vec(0, 0, 0), Vec(1, 0, 0), 1.9, sides: 16) }
            g.moving({ st in .move(st.grip[s] - st.gripAxis[s] * 8.5) }) { g.rod(Vec(-1.4 * f, 0, 0), Vec(1.4 * f, 0, 0), 2.3, sides: 16) }
            g.with(.hub) { g.rod(hub - Vec(4 * f, 0, 0), hub + Vec(4 * f, 0, 0), 5, sides: 26) }
            g.behind { g.post(Vec(hub.x, hub.y / 2, hub.z - (top ? 7 : 0)), Vec(6, hub.y, 7)); g.post(Vec(hub.x, 2.5, hub.z + 10), Vec(6, 5, 70)) }
        }
        g.behind { g.post(Vec(0, top ? pivot.y : 40, pivot.z - 7), Vec(pivot.x * 2, 6, 6)) }
    }

    // MARK: Overhead

    static func overheadPress(_ held: Held = .barbell, seated: Bool = false, machine: Bool = false, arnold: Bool = false) -> FigMove {
        let hips = seated ? Vec(0, 57, -8) : Vec(0, 95.2, 0), lean: Float = seated ? -9 : -2
        let base = hips.y + 45
        return FigMove.rep(out: 1.2, hold: 0.35, back: 1.4, rest: 0.35) { u in
            (seated ? FigPose() : stand).with { p in
                p.hips = hips; p.lean = lean; p.bend = seated ? -2 : -3 * (1 - u)
                if seated { p.legs.at = Vec(19, 0, 30); p.legs.toeOut = 12 } else { p.legs.at = Vec(13, 0, -2.5); p.legs.toeOut = 12 }
                if held == .barbell && !machine {
                    // From the collarbones, past a face that leans out of the way, to over the middle of the feet.
                    let z0 = shoulder(hips, lean).z
                    onBar(&p, 25.5, Vec(0, mix(base + 5, base + 66, u), z0 + mix3(17.5, 19, 1.5, u)), elbows: mix(Vec(0.45, -1, 0.35), Vec(1, 0, 0.5), u), wrist: mix(16, 6, u))
                    p.chin = mix(-9, 3, ramp(u, 0.35, 0.85))
                } else {
                    let z0 = shoulder(hips, lean).z
                    p.arms.mode = .grip; p.arms.wrist = 6
                    p.arms.at = mix3(Vec(43, base + 12, z0 + 5), Vec(36, base + 40, z0 + 3), Vec(17, base + 65, z0 + 1), u)
                    p.arms.axis = Vec(-1, 0, 0.12); p.arms.toward = Vec(1, -0.6, 0.3)
                    if machine { p.arms.at = mix3(Vec(36, base + 10, z0 + 8), Vec(34, base + 36, z0 + 7), Vec(27, base + 62, z0 + 5), u) }
                    if arnold {
                        // Palms start facing the body and turn forward on the way up.
                        let a = rad(mix(4, 172, ramp(u, 0.05, 0.75)))
                        p.arms.at = mix3(Vec(19, base + 9, z0 + 22), Vec(37, base + 28, z0 + 11), Vec(17, base + 65, z0 + 1), u)
                        p.arms.axis = Vec(cos(a), 0, -sin(a) * 0.9 - 0.1); p.arms.toward = mix(Vec(0.35, -1, 0.4), Vec(1, -0.5, 0.3), ramp(u, 0, 0.6))
                    }
                }
                p.arms.straight = lock(1 - u)
            }
        }
        .with { g in
            if seated {
                if machine { seat(g, hips: hips, lean: lean); leverMachine(g, pivot: Vec(43, 112, -42), top: false) } else {
                    g.inclineBench(angle: 90 + lean, hinge: hips - trunk(Vec(), lean, up: 8, out: 7.9), back: held == .barbell ? 68 : 74, seat: 38, seatTilt: 3)
                }
            }
            if !machine { if held == .barbell { g.barbell() } else { g.dumbbells() } }
        }
        .seen(-36, swing: 20)
    }

    /// Where a landmine holds the far end of the bar.
    private static let mine = Vec(0, 6, 176)

    static let landminePress: FigMove = .rep(out: 1.1, hold: 0.35, back: 1.3) { u in
        stand.with { p in
            p.hips = Vec(0, 93, mix(-6, 2, u)); p.lean = mix(4, 14, u); p.chin = -6
            p.legL.at = Vec(12, 0, 14); p.legR.at = Vec(12, 0, -24); p.legR.heel = mix(10, 22, u); p.legR.toeOut = 10
            // One hand above the other on the bar's end, which swings up around its other end on the floor.
            let a = rad(mix(41, 58, u)), d = Vec(0, sin(a), -cos(a)), at = mine + d * 199
            p.arms.mode = .grip; p.arms.axis = d; p.arms.toward = mix(Vec(0.75, -1, -0.15), Vec(0.7, -1, -0.2), u); p.arms.wrist = 6; p.arms.thick = 0.95
            p.armL.at = at + d * 5.3; p.armR.at = at - d * 5.3
        }
    }
    .with { g in
        g.moving({ st in let m = (st.grip[0] + st.grip[1]) / 2; return .along(m - mine, at: m) }) {
            g.with(.chrome) { g.rod(Vec(-21, 0, 0), Vec(11, 0, 0), 2.4, sides: 20); g.rod(Vec(-198, 0, 0), Vec(-21, 0, 0), 1.4, sides: 16) }
            g.with(.hub) { g.rod(Vec(-23, 0, 0), Vec(-21, 0, 0), 3.6, sides: 22) }
            g.plate(Vec(-16, 0, 0), along: Vec(1, 0, 0), 15, 4)
        }
        g.post(Vec(0, 2.5, 178), Vec(34, 5, 34)); g.with(.hub) { g.rod(Vec(-5, 6, 176), Vec(5, 6, 176), 4) }
    }
    .seen(-68, swing: 16)

    // MARK: Push-ups and dips

    /// A straight body between the shoulders and the ankles.
    static func plank(shoulderY: Float, shoulderZ: Float, ankle: Vec, sag: Float = 0) -> (Vec, Float) {
        // From the ankles up: 85.6 to the hips, 45.3 on to the shoulders.
        let dy = shoulderY - ankle.y, dz = shoulderZ - ankle.z, l = (dy * dy + dz * dz).squareRoot()
        let h = Vec(0, ankle.y + dy * 85.6 / l, ankle.z + dz * 85.6 / l)
        return (Vec(0, h.y - sag, h.z), deg(atan2(dz, dy)) - 3.2)
    }

    enum PushUpStyle { case regular, incline, decline, close, pseudo }

    static func pushUp(_ style: PushUpStyle = .regular) -> FigMove {
        .rep(out: 1.2, hold: 0.2, back: 0.9, rest: 0.3) { u in
            FigPose().with { p in
                let hand: Float = style == .incline ? 44 : 0, foot: Float = style == .decline ? 40 : 0
                // The ankles turn about the balls of the feet, which carries the body a little forward on the way down.
                func tip(_ u: Float) -> Float { style == .incline ? 58 : (style == .pseudo ? 74 : mix(70, 87, u)) }
                func ankle(_ u: Float) -> Vec { Vec(0, foot + 3.67, 0) + Quat(tip(u), about: Vec(1, 0, 0)) * Vec(0, 5.88, -13.68) }
                // Body length is fixed, so the shoulders travel on an arc around the feet.
                func ahead(_ y: Float, _ a: Vec) -> Float { a.z + (130.9 * 130.9 - (y - a.y) * (y - a.y)).squareRoot() }
                // Straight arms at the top.
                let above: Float
                switch style { case .close: above = 55.6; case .pseudo: above = 55.7; case .incline: above = 57.1; case .decline: above = 58; case .regular: above = 57.4 }
                let top = hand + above, low: Float = hand + (style == .close || style == .pseudo ? 26 : (style == .decline ? 25 : 23.5))
                let y = mix(top, low, u), heel = tip(u)
                (p.hips, p.lean) = plank(shoulderY: y, shoulderZ: ahead(y, ankle(u)), ankle: ankle(u))
                p.chin = -14; p.bend = 1
                p.legs.at = Vec(8, foot, -13.7); p.legs.toeOut = 0; p.legs.heel = heel; p.legs.knee = Vec(0, -1, 0)
                // The hands stand beside the lower chest at the bottom, so the forearms stay close to upright.
                let reach = ahead(top, ankle(0))
                p.arms.mode = .flat; p.arms.palm = Vec(0, -1, 0); p.arms.fist = 0
                switch style {
                case .close: p.arms.at = Vec(8.5, hand, reach - 6); p.arms.axis = Vec(-0.45, 0, 1); p.arms.toward = Vec(0.5, -0.6, -0.9)
                case .pseudo: p.arms.at = Vec(24, hand, reach - 15); p.arms.axis = Vec(1, 0, -0.35); p.arms.toward = Vec(0.15, -0.9, -0.9)
                case .incline: p.arms.at = Vec(28, hand, reach + 5); p.arms.axis = Vec(0.12, 0, 1); p.arms.toward = Vec(0.5, -0.6, -0.9)
                case .decline: p.arms.at = Vec(30, hand, reach - 5); p.arms.axis = Vec(0.12, 0, 1); p.arms.toward = Vec(0.25, -0.3, -1)
                case .regular: p.arms.at = Vec(29, hand, reach); p.arms.axis = Vec(0.12, 0, 1); p.arms.toward = Vec(0.35, -0.3, -1)
                }
            }
        }
        .with { g in
            switch style {
            case .incline:
                crossBench(g, z: 131, top: 44)
            case .decline:
                crossBench(g, z: 0, top: 40)
            default: break
            }
        }
        .seen(style == .close ? -52 : -58, swing: 20, pitch: 12)
    }

    static let pikePushUp: FigMove = .rep(out: 1.3, hold: 0.25, back: 1.0) { u in
        FigPose().with { p in
            // Straight legs that tip forward over the balls of the feet while the shoulders come down in front of the hands.
            p.legs.at = Vec(9, 0, -59); p.legs.heel = mix(36, 56, u); p.legs.toeOut = 0
            let ankle = toes(p.legs.heel) + Vec(0, 0, 13.68 + p.legs.at.z), neck = mix3(Vec(0, 60, 17), Vec(0, 47, 42), Vec(0, 34, 58), u)
            p.hips = FigureBody.reach(neck, ankle, 45.2, 85.9, toward: Vec(0, 1, 0)).0
            let d = neck - p.hips
            p.lean = deg(atan2(d.z, d.y)) - 1; p.bend = 2; p.chin = mix(-8, -22, u)
            p.arms.mode = .flat; p.arms.at = Vec(27, 0, 44); p.arms.axis = Vec(0.1, 0, 1); p.arms.palm = Vec(0, -1, 0); p.arms.fist = 0; p.arms.toward = Vec(0.4, -0.9, -0.2)
        }
    }
    .seen(-96, swing: 16, pitch: 9)

    static func dips(slow: Bool = false, assisted: Bool = false, weighted: Bool = false) -> FigMove {
        FigMove.rep(out: slow ? 2.8 : 1.3, hold: 0.25, back: 1.1) { u in
            FigPose().with { p in
                p.hips = Vec(0, mix(102.1, 73, u), mix(1.6, -9, u)); p.lean = mix(6, 24, u); p.chin = -10 * u; p.bend = 3
                p.legs.mode = .angles; p.legs.hip = mix(6, 14, u); p.legs.bend = mix(82, 92, u); p.legs.out = 2; p.legs.point = 24; p.legs.turn = 2
                if assisted { p.hips.y += 24; p.legs.hip = mix(12, 30, u); p.legs.bend = mix(96, 96, u); p.legs.out = 5 }
                p.arms.mode = .grip; p.arms.at = Vec(27, assisted ? 106 : 82, 1); p.arms.axis = Vec(0, 0, 1); p.arms.toward = Vec(0.35, 0, -1); p.arms.wrist = 14; p.arms.shrug = -6 * (1 - u)
            }
        }
        .with { g in
            g.dipBars(y: assisted ? 106 : 82)
            if assisted { kneePad(g, back: -66) }
            if weighted { beltPlate(g) }
        }
        .seen(assisted ? -54 : -46)
    }

    static let benchDips: FigMove = .rep(out: 1.2, hold: 0.25, back: 1.0) { u in
        FigPose().with { p in
            p.hips = Vec(0, mix(48.8, 25, u), mix(1.1, 2, u)); p.lean = mix(-4, 3, u); p.chin = 0
            p.legs.at = Vec(10, 1.4, 63); p.legs.toeOut = 6; p.legs.tip = -8; p.legs.knee = Vec(0, 1, 0)
            // The palms rest on the edge, the fingers hang over it.
            p.arms.mode = .flat; p.arms.at = Vec(23, 42, -16.5); p.arms.axis = Vec(0.12, -0.3, 1); p.arms.palm = Vec(0, -1, -0.3); p.arms.fist = 0.3; p.arms.toward = Vec(0.25, 0, -1); p.arms.shrug = 8 * u
        }
    }
    .with { crossBench($0, z: -27, top: 42) }
    .seen(-52)
}
