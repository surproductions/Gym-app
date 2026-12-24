import Foundation

// A pose is written the way a coach would say it: where the hips are, how far the trunk leans and bends, where the
// hands and feet go and which way the elbows and knees point. FigureBody.solve turns it into joints, with the
// shoulder blades, forearm twist, wrists and fingers following on their own.

/// What a hand or foot target is measured from.
enum FigSpace { case world, chest, pelvis, head }

/// One arm. Directions and positions are mirrored for you: x is always outward from the middle of the body.
struct FigArm {
    enum Mode { case angles, grip, flat }
    /// Taking hold of something closes the hand; a looser hold is set after it.
    var mode = Mode.angles { didSet { if mode == .grip { fist = 1 } } }
    var space = FigSpace.world

    // .angles: the arm by joint angles, in the chest's own directions.
    /// How far the upper arm is lifted: 0 hangs down, 90 is level, 180 straight up.
    var raise: Float = 0
    /// Which way it is lifted: 0 straight ahead, 90 out to the side, beyond 90 behind, below 0 across the body.
    var plane: Float = 0
    /// Elbow bend: 0 straight.
    var elbow: Float = 0
    /// Forearm turn: 90 palm up (curl), 0 thumb up (hammer), −90 palm down.
    var turn: Float = 0

    // .grip / .flat: the hand goes to a point.
    /// The middle of the held bar or handle, or where the flat palm rests.
    var at = Vec(20, 100, 20)
    /// Along the handle toward the thumb; for a flat hand, where the fingers point.
    var axis = Vec(-1, 0, 0)
    /// For a flat hand: the way the palm faces.
    var palm = Vec(0, -1, 0)

    /// .angles: which way the forearm folds. .grip/.flat: which way the elbow points. In the chest's directions.
    var toward = Vec(0, 0, 1)
    /// Bend at the wrist: + back, − toward the palm.
    var wrist: Float = 8
    /// .grip/.flat: 1 holds the arm nearly straight whatever the distance: the hand moves on along the arm's own line,
    /// keeping its distance from the middle of the body. 0 puts it exactly at `at`.
    var straight: Float = 0
    /// Fingers: 1 closed around a bar, 0.5 relaxed, 0 flat.
    var fist: Float = 1
    /// How much thicker than a bar the thing in the hand is, measured from its middle.
    var thick: Float = 0
    /// Extra shoulder movement on top of what the arm's own position brings: up (shrug) and forward (reach).
    var shrug: Float = 0
    var reach: Float = 0

    static func + (a: FigArm, b: FigArm) -> FigArm {
        var r = a
        r.raise += b.raise; r.plane += b.plane; r.elbow += b.elbow; r.turn += b.turn; r.at += b.at; r.axis += b.axis
        r.palm += b.palm; r.toward += b.toward; r.straight += b.straight; r.wrist += b.wrist; r.fist += b.fist; r.thick += b.thick; r.shrug += b.shrug; r.reach += b.reach
        return r
    }
    static func * (a: FigArm, k: Float) -> FigArm {
        var r = a
        r.raise *= k; r.plane *= k; r.elbow *= k; r.turn *= k; r.at *= k; r.axis *= k
        r.palm *= k; r.toward *= k; r.straight *= k; r.wrist *= k; r.fist *= k; r.thick *= k; r.shrug *= k; r.reach *= k
        return r
    }
}

/// One leg, mirrored the same way.
struct FigLeg {
    enum Mode { case planted, angles }
    var mode = Mode.planted
    var space = FigSpace.world

    // .planted: the sole goes to a point.
    /// The spot on the floor (or plate, or box) under the ankle.
    var at = Vec(12, 0, 0)
    /// Toes turned out.
    var toeOut: Float = 8
    /// The whole foot tipped: + toes down, − toes up.
    var tip: Float = 0
    /// Heel lifted, pivoting on the ball of the foot; the toes stay flat (as far as toes bend: 60°).
    var heel: Float = 0
    /// Which way the knee points (added to the toes' direction).
    var knee = Vec(0, 0, 0)

    // .angles: from the pelvis.
    /// Thigh lifted forward (−: back) and out to the side.
    var hip: Float = 0
    var out: Float = 4
    var bend: Float = 0
    /// Foot pointed: 0 at a right angle to the shin.
    var point: Float = 0
    /// Thigh turned out.
    var turn: Float = 6

    static func + (a: FigLeg, b: FigLeg) -> FigLeg {
        var r = a
        r.at += b.at; r.toeOut += b.toeOut; r.tip += b.tip; r.heel += b.heel; r.knee += b.knee
        r.hip += b.hip; r.out += b.out; r.bend += b.bend; r.point += b.point; r.turn += b.turn
        return r
    }
    static func * (a: FigLeg, k: Float) -> FigLeg {
        var r = a
        r.at *= k; r.toeOut *= k; r.tip *= k; r.heel *= k; r.knee *= k
        r.hip *= k; r.out *= k; r.bend *= k; r.point *= k; r.turn *= k
        return r
    }
}

struct FigPose {
    /// Halfway between the hip joints. Standing tall is about (0, 95, 0).
    var hips = Vec(0, 95, 0)
    /// The pelvis: leaning forward (90 = face down, −90 = on the back), turned to the left, tilted to the left.
    var lean: Float = 0
    var turn: Float = 0
    var tilt: Float = 0
    /// The spine on top of that: rounded forward (− arched), bent to the left, twisted to the left.
    var bend: Float = 0
    var side: Float = 0
    var twist: Float = 0
    /// The head: chin toward the chest (− looking up) and turned to the left.
    var chin: Float = 0
    var look: Float = 0
    var armL = FigArm(), armR = FigArm()
    var legL = FigLeg(), legR = FigLeg()

    /// Sets both arms or legs the same (mirrored).
    var arms: FigArm { get { armL } set { armL = newValue; armR = newValue } }
    var legs: FigLeg { get { legL } set { legL = newValue; legR = newValue } }

    static func + (a: FigPose, b: FigPose) -> FigPose {
        var r = a
        r.hips += b.hips; r.lean += b.lean; r.turn += b.turn; r.tilt += b.tilt; r.bend += b.bend; r.side += b.side
        r.twist += b.twist; r.chin += b.chin; r.look += b.look
        r.armL = a.armL + b.armL; r.armR = a.armR + b.armR; r.legL = a.legL + b.legL; r.legR = a.legR + b.legR
        return r
    }
    static func * (a: FigPose, k: Float) -> FigPose {
        var r = a
        r.hips *= k; r.lean *= k; r.turn *= k; r.tilt *= k; r.bend *= k; r.side *= k; r.twist *= k; r.chin *= k; r.look *= k
        r.armL = a.armL * k; r.armR = a.armR * k; r.legL = a.legL * k; r.legR = a.legR * k
        return r
    }

    /// A copy with changes: `standing.with { $0.lean = 20 }`.
    func with(_ change: (inout FigPose) -> Void) -> FigPose { var p = self; change(&p); return p }
}

/// Where everything ended up.
struct FigState {
    /// Each bone's turn from its rest position, and where its joint is.
    var turn = [Quat](repeating: .none, count: Bone.count)
    var joint = [Vec](repeating: Vec(), count: Bone.count)
    /// The middle of each closed hand, the direction of the bar through it (toward the thumb) and out of the palm.
    var grip = [Vec(), Vec()], gripAxis = [Vec(), Vec()], gripPalm = [Vec(), Vec()]
    /// Where each palm touches what it leans on.
    var rest = [Vec(), Vec()]
    /// How many centimetres a hand or foot fell short of its target (left arm, right arm, left leg, right leg).
    var short: [Float] = [0, 0, 0, 0]
    /// Elbow and knee bend in degrees, in the same order.
    var flex: [Float] = [0, 0, 0, 0]
    /// How far each wrist is bent, in degrees.
    var wrist: [Float] = [0, 0]
    /// How far through the repetition this is (0 to 1).
    var phase: Float = 0

    /// A point fixed to a bone, given where it is in the rest pose.
    func place(_ rest: Vec, on bone: Int, _ body: FigureBody) -> Vec {
        joint[bone] + turn[bone] * (rest - body.joint[bone])
    }
}

extension FigureBody {
    /// Turns a pose into joints.
    func solve(_ p: FigPose) -> FigState {
        var st = FigState()
        let X = Vec(1, 0, 0), Y = Vec(0, 1, 0), Z = Vec(0, 0, 1)

        // Trunk, from the pelvis up.
        st.turn[0] = Quat(p.turn, about: Y) * Quat(-p.tilt, about: Z) * Quat(p.lean, about: X)
        st.joint[0] = p.hips
        func follow(_ b: Int, _ q: Quat) {
            let up = parent[b]
            st.joint[b] = st.joint[up] + st.turn[up] * (joint[b] - joint[up])
            st.turn[b] = st.turn[up] * q
        }
        let share: [Float] = [0.27, 0.26, 0.25, 0.22]
        for k in 0..<4 {
            follow(1 + k, Quat(p.twist * share[3 - k], about: Y) * Quat(-p.side * share[k], about: Z) * Quat(p.bend * share[k], about: X))
        }
        let nod: [Float] = [0.3, 0.3, 0.4]
        for k in 0..<3 { follow(5 + k, Quat(p.look * nod[k], about: Y) * Quat(p.chin * nod[k], about: X)) }

        for s in 0..<2 {
            solveArm(s, s == 0 ? p.armL : p.armR, &st)
            solveLeg(s, s == 0 ? p.legL : p.legR, &st)
        }
        return st
    }

    private func world(_ v: Vec, _ space: FigSpace, _ st: FigState) -> Vec {
        switch space {
        case .world: return v
        case .chest: return st.joint[Bone.chest] + st.turn[Bone.chest] * v
        case .pelvis: return st.joint[Bone.pelvis] + st.turn[Bone.pelvis] * v
        case .head: return st.joint[Bone.head] + st.turn[Bone.head] * v
        }
    }
    private func direction(_ v: Vec, _ space: FigSpace, _ st: FigState) -> Vec {
        switch space {
        case .world: return v
        case .chest: return st.turn[Bone.chest] * v
        case .pelvis: return st.turn[Bone.pelvis] * v
        case .head: return st.turn[Bone.head] * v
        }
    }

    /// Two bones reaching a point: where the middle joint goes, and how far short the end falls.
    static func reach(_ root: Vec, _ target: Vec, _ l1: Float, _ l2: Float, toward pole: Vec) -> (Vec, Float) {
        let to = target - root
        let far = to.length
        let d = min(max(far, abs(l1 - l2) + 0.5), (l1 + l2) * 0.9995)
        let dir = to.unit
        let along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        let out = max(0, l1 * l1 - along * along).squareRoot()
        return (root + dir * along + pole.across(dir).unit * out, max(0, far - d))
    }

    private func solveArm(_ s: Int, _ a: FigArm, _ st: inout FigState) {
        let m = sides[s], b = Bone.side(s)
        let flip = Vec(s == 0 ? 1 : -1, 1, 1), sign: Float = s == 0 ? 1 : -1
        let chest = st.turn[Bone.chest]
        let clav = b + Bone.clavicle, sh = b + Bone.shoulder, up1 = b + Bone.upperArm1
        st.joint[clav] = st.joint[Bone.chest] + chest * (joint[clav] - joint[Bone.chest])

        // The shoulder blade moves with the arm: up as it rises, forward as it reaches, back as it pulls. The arm's
        // position depends on it and the other way round, so go round a few times.
        var dir = Vec(0, -1, 0), elbow = Vec(), wrist = Vec(), fore = Vec(), shoulder = Vec(), hingeAxis = Vec()
        var hand = Quat.none
        /// How far the bar lies slanted across the palm, its thumb end toward the fingers.
        var slant: Float = 0
        func girdle(_ d: Vec) -> (Quat, Quat) {
            let lift = deg(acos(max(-1, min(1, -d.y))))
            let up = 34 * ramp(lift, 25, 175) + a.shrug
            let fwd = (d.z > 0 ? 15 * d.z : 17 * d.z) * ramp(lift, 5, 75) + 10 * max(0, -d.x) + a.reach
            let q = Quat(-sign * fwd, about: Vec(0, 1, 0)) * Quat(sign * up, about: Vec(0, 0, 1))
            return (chest * Quat.slerp(.none, q, 0.55), chest * q)
        }
        /// The hand on a bar: the bar runs through it toward the thumb and the wrist stays in line with the forearm. An arm
        /// that comes in at a slant takes the bar slantwise across the palm, so the wrist hardly bends sideways.
        func onBar(_ k: Vec, _ f: Vec) -> Quat {
            let d0 = f.across(k).unit
            let n0 = s == 0 ? d0.cross(k) : k.cross(d0)
            let w = rad(a.wrist)
            let d1 = d0 * cos(w) - n0 * sin(w)
            let lean = deg(asin(max(-1, min(1, f.dot(k))))), most: Float = lean > 0 ? 22 : 9
            slant = most * tanh(0.85 * lean / most)
            let c = cos(rad(slant)), v = sin(rad(slant))
            return Quat.frame(m.thumb, m.fingers, to: k * c - d1 * v, d1 * c + k * v)
        }
        let pole = (chest * (a.toward * flip)).unit, held = m.grip + m.palm * a.thick
        /// From the shoulder to the wrist with the elbow bent by only 7°.
        let open = (m.upperLength * m.upperLength + m.foreLength * m.foreLength + 2 * m.upperLength * m.foreLength * cos(rad(7))).squareRoot()
        if a.mode == .angles {
            let r = rad(a.raise), q = rad(a.plane)
            dir = Vec(sin(r) * sin(q), -cos(r), sin(r) * cos(q))
        } else {
            let from = st.joint[Bone.chest] + chest * (joint[up1] - joint[Bone.chest])
            dir = (chest.inverse * (world(a.at * flip, a.space, st) - from)).unit * flip
            fore = (world(a.at * flip, a.space, st) - from).unit
        }
        /// The forearm the hand is turned for. It moves halfway toward the real one each time: with the arm nearly straight, a
        /// small move of the wrist swings the elbow so far that going all the way would never settle.
        var aim = fore
        for _ in 0..<4 {
            let (qc, qs) = girdle(dir)
            st.turn[clav] = qc
            st.joint[sh] = st.joint[clav] + qc * (joint[sh] - joint[clav])
            st.turn[sh] = qs
            shoulder = st.joint[sh] + qs * (joint[up1] - joint[sh])
            if a.mode == .angles {
                let u = chest * (dir * flip)
                elbow = shoulder + u * m.upperLength
                hingeAxis = u.cross(pole).unit
                fore = Quat(a.elbow, about: hingeAxis) * u
                wrist = elbow + fore * m.foreLength
                break
            }
            let target = world(a.at * flip, a.space, st)
            let k = direction(a.axis * flip, a.space, st).unit
            for _ in 0..<(a.mode == .grip ? 24 : 2) {
                if a.mode == .grip {
                    hand = onBar(k, aim)
                    wrist = target - hand * held
                } else {
                    let n = direction(a.palm * flip, a.space, st).unit
                    hand = Quat.frame(m.palm, m.fingers, to: n, k)
                    wrist = target - hand * m.heel
                }
                if a.straight > 0 {
                    let v = wrist - shoulder, on = Vec(0, v.y, v.z)
                    let full = max(1, open * open - v.x * v.x).squareRoot()
                    wrist = shoulder + Vec(v.x, 0, 0) + on * mix(1, full / max(1, on.length), min(1, a.straight))
                }
                let (e, gap) = Self.reach(shoulder, wrist, m.upperLength, m.foreLength, toward: pole)
                elbow = e; st.short[s] = gap
                fore = (wrist - elbow).unit
                if a.mode == .grip && (fore - aim).length < 0.004 { break }
                aim = (aim + fore).unit
            }
            dir = (chest.inverse * (elbow - shoulder)).unit * flip
        }

        let u = (elbow - shoulder).unit
        let bendAxis = u.cross(fore)
        if a.mode != .angles {
            hingeAxis = bendAxis.length > 0.05 ? bendAxis.unit : pole.cross((wrist - shoulder).unit).unit
        }
        st.flex[s] = deg(acos(max(-1, min(1, u.dot(fore)))))

        // Upper arm: the half by the shoulder turns less around its own length than the half by the elbow.
        let upper = Quat.frame(m.armUp, m.elbowAxis, to: u, hingeAxis)
        let base = st.turn[sh]
        let swing = Quat.from((base * m.armUp), to: u) * base
        // Overhead the arm is always turned inward to get there: counting it the other way round would make the shoulder
        // flip from one side to the other.
        let middle = -90 * ramp(deg(acos(max(-1, min(1, -(chest.inverse * u).y)))), 50, 130)
        var tw = sign * (upper * swing.inverse).twist(about: u)
        if tw > middle + 180 { tw -= 360 } else if tw < middle - 180 { tw += 360 }
        st.turn[up1] = Quat(sign * tw * 0.45, about: u) * swing
        st.turn[up1 + 1] = upper
        st.joint[up1] = shoulder
        st.joint[up1 + 1] = shoulder + st.turn[up1] * (joint[up1 + 1] - joint[up1])

        // Forearm and hand.
        let lower = Quat.frame(m.foreArm, m.elbowAxis, to: fore, hingeAxis)
        if a.mode == .angles {
            let k = Quat(-sign * a.turn, about: fore) * hingeAxis.cross(fore)
            hand = onBar(k.unit, fore)
        }
        let f1 = b + Bone.foreArm1, f2 = b + Bone.foreArm2, h = b + Bone.hand
        let rel = hand * lower.inverse
        let straight = Quat.from((hand * lower.inverse) * fore, to: fore)
        let ft = (straight * rel).twist(about: fore)
        st.turn[f1] = Quat(ft * 0.25, about: fore) * lower
        st.turn[f2] = Quat(ft * 0.8, about: fore) * lower
        st.joint[f1] = elbow
        st.joint[f2] = elbow + fore * (joint[f2] - joint[f1]).length
        st.turn[h] = hand
        st.joint[h] = wrist
        st.wrist[s] = deg(acos(max(-1, min(1, (hand * m.fingers).dot(fore)))))
        st.grip[s] = wrist + hand * held
        st.rest[s] = wrist + hand * m.heel
        st.gripAxis[s] = hand * (m.thumb * cos(rad(slant)) + m.fingers * sin(rad(slant)))
        st.gripPalm[s] = hand * m.palm
        solveFingers(s, a, slant, &st)
    }

    /// Finger bends for a flat and a relaxed hand: knuckle, middle joint, tip.
    private static let flatHand: [Float] = [3, 4, 3], relaxedHand: [Float] = [28, 38, 22]
    /// The thumb's three bones for a flat, a relaxed and a closed hand (toward the fingers, the thumb side, the palm).
    private static let thumbShapes: [[Vec]] = [[Vec(0.62, 0.78, 0.10), Vec(0.80, 0.60, 0.05), Vec(0.88, 0.47, 0.05)],
                                               [Vec(0.60, 0.70, 0.40), Vec(0.80, 0.42, 0.42), Vec(0.88, 0.25, 0.40)],
                                               [Vec(0.62, 0.56, 0.54), Vec(0.74, -0.04, 0.67), Vec(0.98, -0.16, -0.08)]]
    /// Half the thickness of anything held, and of each finger.
    static let barRadius: Float = 1.45
    private static let fingerRadius: [Float] = [0, 0.80, 0.82, 0.76, 0.66]

    private func solveFingers(_ s: Int, _ a: FigArm, _ slant: Float, _ st: inout FigState) {
        let m = sides[s], b = Bone.side(s), h = b + Bone.hand
        let hand = st.turn[h]
        func stage(_ fist: Float) -> (Int, Float) { let t = max(0, min(1, fist)) * 2, i = min(1, Int(t)); return (i, t - Float(i)) }
        let (i, f) = stage(a.fist), (ti, tf) = stage(a.fist - a.thick * 0.25)
        let axis = m.fingers.cross(m.palm).unit
        for finger in 0..<5 {
            let first = b + Bone.fingers + finger * 3
            func bone(_ k: Int) -> Vec { k < 3 ? joint[first + k] : fingertip[s * 5 + finger] }
            // A closed finger lies around the bar: each bone just touches it.
            var closed: [Float] = [0, 0, 0]
            if finger > 0 && i == 1 {
                let r = Self.barRadius + a.thick + Self.fingerRadius[finger]
                let c = m.grip + m.palm * a.thick - (joint[first] - joint[h])
                let cx = c.dot(m.fingers) - c.dot(m.thumb) * tan(rad(slant)), cy = c.dot(m.palm), d = max(r * 1.02, (cx * cx + cy * cy).squareRoot())
                let l1 = (bone(1) - bone(0)).length, l2 = (bone(2) - bone(1)).length
                let a = max(0.05, l1 - (d * d - r * r).squareRoot()), e = max(0.05, l2 - a)
                closed[0] = deg(atan2(cy, cx) - asin(r / d))
                closed[1] = closed[0] + deg(2 * atan(a / r))
                closed[2] = closed[1] + deg(2 * atan(e / r))
            }
            var from = h, flat: Float = 0, relaxed: Float = 0
            for k in 0..<3 {
                let rest = (bone(k + 1) - bone(k)).unit
                if finger == 0 {
                    let w = mix(Self.thumbShapes[ti][k], Self.thumbShapes[ti + 1][k], tf).unit
                    let want = (m.fingers * w.x + m.thumb * w.y + m.palm * w.z).unit
                    st.turn[first + k] = hand * Quat.from(rest, to: want)
                } else {
                    flat += Self.flatHand[k]; relaxed += Self.relaxedHand[k] * (finger == 4 ? 1.06 : 1)
                    let total = i == 0 ? mix(flat, relaxed, f) : mix(relaxed, closed[k], f)
                    let now = deg(atan2(rest.dot(m.palm), rest.dot(m.fingers)))
                    st.turn[first + k] = hand * Quat(total - now, about: axis)
                }
                st.joint[first + k] = st.joint[from] + st.turn[from] * (joint[first + k] - joint[from])
                from = first + k
            }
        }
    }

    private func solveLeg(_ s: Int, _ l: FigLeg, _ st: inout FigState) {
        let m = sides[s], b = Bone.side(s)
        let flip = Vec(s == 0 ? 1 : -1, 1, 1), sign: Float = s == 0 ? 1 : -1
        let hipBone = b + Bone.thigh1, kneeBone = b + Bone.shin1, footBone = b + Bone.foot
        let pelvis = st.turn[Bone.pelvis]
        let hip = st.joint[Bone.pelvis] + pelvis * (joint[hipBone] - joint[Bone.pelvis])
        var knee = Vec(), ankle = Vec(), foot = Quat.none, toes = Quat.none, hinge = Vec()
        switch l.mode {
        case .planted:
            let yaw = Quat(sign * l.toeOut, about: Vec(0, 1, 0))
            let base = l.space == .world ? Quat.none : (l.space == .pelvis ? pelvis : st.turn[l.space == .chest ? Bone.chest : Bone.head])
            let ahead = Quat.from(m.toe, to: Vec(0, 0, 1))
            let flat = base * yaw * Quat(l.tip, about: Vec(1, 0, 0))
            let at = world(l.at * flip, l.space, st)
            // Lift the heel by turning around the joint of the toes, which stay where they are.
            let ball = at + flat * (ahead * m.ball)
            let raised = flat * Quat(l.heel, about: Vec(1, 0, 0))
            ankle = ball + raised * (ahead * (m.ankle - m.ball))
            foot = raised * ahead
            toes = flat * ahead
            let pole = (flat * Vec(0, 0, 1)) + (flat * Vec(0, 1, 0)) * 0.35 + direction(l.knee * flip, l.space, st)
            let (k, gap) = Self.reach(hip, ankle, m.thighLength, m.shinLength, toward: pole)
            knee = k; st.short[2 + s] = gap
            hinge = pole.cross((ankle - hip).unit).unit
        case .angles:
            // The thigh from the pelvis, then the knee folds the shin behind it.
            let q = pelvis * Quat(-l.hip, about: Vec(1, 0, 0)) * Quat(sign * l.out, about: Vec(0, 0, 1)) * Quat(sign * l.turn, about: Vec(0, 1, 0))
            let u = q * Vec(0, -1, 0)
            hinge = q * Vec(1, 0, 0)
            knee = hip + u * m.thighLength
            let f = Quat(l.bend, about: hinge) * u
            ankle = knee + f * m.shinLength
            // The foot at a right angle to the shin, then pointed.
            let ahead = Quat(-90 + l.point, about: hinge) * f
            foot = Quat.frame(m.toe, Vec(0, 1, 0), to: ahead, -f)
            toes = foot
        }
        let u = (knee - hip).unit, f = (ankle - knee).unit
        st.flex[2 + s] = deg(acos(max(-1, min(1, u.dot(f)))))
        // Close to straight, the bend plane comes from where the knee points, not from the tiny bend itself.
        let bent = u.cross(f)
        if bent.length > 0.12 { hinge = bent.unit }

        let upper = Quat.frame(m.thigh, m.kneeAxis, to: u, hinge)
        let swing = Quat.from(pelvis * m.thigh, to: u) * pelvis
        let tw = (upper * swing.inverse).twist(about: u)
        st.turn[hipBone] = Quat(tw * 0.5, about: u) * swing
        st.turn[hipBone + 1] = upper
        st.joint[hipBone] = hip
        st.joint[hipBone + 1] = hip + st.turn[hipBone] * (joint[hipBone + 1] - joint[hipBone])
        let lower = Quat.frame(m.shin, m.kneeAxis, to: f, hinge)
        let rel = foot * lower.inverse
        let tilt = Quat.from(rel * f, to: f)
        let ft = max(-40, min(40, (tilt * rel).twist(about: f)))
        st.turn[kneeBone] = lower
        st.turn[kneeBone + 1] = Quat(ft * 0.5, about: f) * lower
        st.joint[kneeBone] = knee
        st.joint[kneeBone + 1] = knee + f * (joint[kneeBone + 1] - joint[kneeBone]).length
        st.turn[footBone] = foot
        st.joint[footBone] = ankle
        st.turn[footBone + 1] = toes
        st.joint[footBone + 1] = ankle + foot * (joint[footBone + 1] - joint[footBone])
    }
}
