import Foundation

// The figure that shows each exercise: a lean man in one plain color, a real human body mesh on a skeleton. This file is the body itself (its
// shape, its bones and how a pose becomes joint positions). FigurePose.swift describes poses, FigureGear.swift the
// equipment, FigureMoves.swift the exercises and FigureView.swift draws it all.
//
// Units are centimetres. x points to the figure's left, y up and z the way it faces.

typealias Vec = SIMD3<Float>

extension SIMD3 where Scalar == Float {
    @inline(__always) func dot(_ b: Vec) -> Float { (self * b).sum() }
    @inline(__always) func cross(_ b: Vec) -> Vec {
        Vec(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }
    @inline(__always) var length: Float { dot(self).squareRoot() }
    @inline(__always) var unit: Vec { let l = length; return l > 1e-6 ? self / l : Vec(0, 1, 0) }
    /// The part of this vector at right angles to a unit direction.
    @inline(__always) func across(_ axis: Vec) -> Vec { self - axis * dot(axis) }
}

@inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func mix(_ a: Vec, _ b: Vec, _ t: Float) -> Vec { a + (b - a) * t }
@inline(__always) func ramp(_ x: Float, _ a: Float, _ b: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
@inline(__always) func rad(_ degrees: Float) -> Float { degrees * .pi / 180 }
@inline(__always) func deg(_ radians: Float) -> Float { radians * 180 / .pi }

/// A rotation (unit quaternion).
struct Quat {
    var v: SIMD4<Float>                                    // x, y, z, w
    static let none = Quat(v: SIMD4(0, 0, 0, 1))

    init(v: SIMD4<Float>) { self.v = v }

    init(_ degrees: Float, about axis: Vec) {
        let h = rad(degrees) / 2, s = sin(h)
        v = SIMD4(axis.x * s, axis.y * s, axis.z * s, cos(h))
    }

    var im: Vec { Vec(v.x, v.y, v.z) }

    static func * (a: Quat, b: Quat) -> Quat {
        let p = a.im, q = b.im
        let i = q * a.v.w + p * b.v.w + p.cross(q)
        return Quat(v: SIMD4(i.x, i.y, i.z, a.v.w * b.v.w - p.dot(q)))
    }

    static func * (q: Quat, p: Vec) -> Vec {
        let t = q.im.cross(p) * 2
        return p + t * q.v.w + q.im.cross(t)
    }

    var inverse: Quat { Quat(v: SIMD4(-v.x, -v.y, -v.z, v.w)) }

    var unit: Quat { let l = (v * v).sum().squareRoot(); return l > 1e-9 ? Quat(v: v / l) : .none }

    /// The shortest turn that takes one unit direction to another.
    static func from(_ a: Vec, to b: Vec) -> Quat {
        let d = a.dot(b)
        if d < -0.99999 {
            let side = abs(a.x) < 0.8 ? Vec(1, 0, 0) : Vec(0, 1, 0)
            return Quat(180, about: a.cross(side).unit)
        }
        let c = a.cross(b)
        return Quat(v: SIMD4(c.x, c.y, c.z, 1 + d)).unit
    }

    /// The turn that takes direction `a` to `b` and, around that, side `s` toward `t`.
    static func frame(_ a: Vec, _ s: Vec, to b: Vec, _ t: Vec) -> Quat {
        let swing = from(a, to: b)
        let p = (swing * s).across(b).unit, q = t.across(b).unit
        let angle = atan2(p.cross(q).dot(b), p.dot(q))
        return Quat(deg(angle), about: b) * swing
    }

    static func slerp(_ a: Quat, _ b: Quat, _ t: Float) -> Quat {
        var d = (a.v * b.v).sum(), w = b.v
        if d < 0 { d = -d; w = -w }
        if d > 0.9995 { return Quat(v: a.v + (w - a.v) * t).unit }
        let th = acos(min(1, d)), s = sin(th)
        return Quat(v: a.v * (sin((1 - t) * th) / s) + w * (sin(t * th) / s))
    }

    /// How far this turns around an axis, in degrees (−180 to 180).
    func twist(about axis: Vec) -> Float {
        var a = 2 * atan2(im.dot(axis), v.w)
        if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
        return deg(a)
    }
}

/// The bones, in the order they are stored.
enum Bone {
    static let pelvis = 0, spine1 = 1, spine2 = 2, spine3 = 3, chest = 4, neck1 = 5, neck2 = 6, head = 7
    static let perSide = 28, count = 64
    // Offsets within one side (left starts at 8, right at 36).
    static let clavicle = 0, shoulder = 1, upperArm1 = 2, upperArm2 = 3, foreArm1 = 4, foreArm2 = 5, hand = 6
    static let fingers = 7                                 // five fingers of three bones, thumb first
    static let thigh1 = 22, thigh2 = 23, shin1 = 24, shin2 = 25, foot = 26, toes = 27
    static func side(_ s: Int) -> Int { 8 + perSide * s }
}

/// The body at rest: its joints, its skin (kept exactly as the graphics chip reads it) and measurements the solver
/// needs, all read from FigureBody.bin.
final class FigureBody {
    static let vertexSize = 36
    /// Muscles marked on the skin: chest, back, shoulders, biceps, triceps, quads, hamstrings, glutes, core, forearms,
    /// calves.
    static let muscles = 11
    /// Skin positions are stored as fractions of this many centimetres around (0, 90, 0).
    static let scale: Float = 128
    static let middle = Vec(0, 90, 0)

    let parent: [Int]
    let joint: [Vec]
    let fingertip: [Vec]                                   // left thumb…little, then right
    let toetip: [Vec]
    let crown: Vec
    let vertices: Data
    let indices: Data
    let vertexCount: Int
    let indexCount: Int

    static let shared: FigureBody? = {
        guard let url = Bundle.main.url(forResource: "FigureBody", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        return FigureBody(data)
    }()

    init?(_ d: Data) {
        guard d.count > 24, d.prefix(4) == Data("GFB1".utf8) else { return nil }
        func u32(_ o: Int) -> Int { d.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: o, as: UInt32.self)) } }
        func vec(_ o: Int) -> Vec {
            d.withUnsafeBytes { b in
                Vec(b.loadUnaligned(fromByteOffset: o, as: Float.self), b.loadUnaligned(fromByteOffset: o + 4, as: Float.self),
                    b.loadUnaligned(fromByteOffset: o + 8, as: Float.self))
            }
        }
        let bones = u32(4), tips = u32(8), nv = u32(12), ni = u32(16)
        var o = 24
        guard bones == Bone.count, tips == 13, d.count == o + bones * 16 + tips * 12 + nv * Self.vertexSize + ni * 2 else { return nil }
        parent = (0..<bones).map { i in Int(Int32(bitPattern: UInt32(u32(24 + i * 4)))) }
        o += bones * 4
        joint = (0..<bones).map { vec(o + $0 * 12) }
        o += bones * 12
        let t = (0..<tips).map { vec(o + $0 * 12) }
        fingertip = Array(t[0..<10]); toetip = [t[10], t[11]]; crown = t[12]
        o += tips * 12
        vertexCount = nv; indexCount = ni
        vertices = d.subdata(in: d.startIndex + o ..< d.startIndex + o + nv * Self.vertexSize)
        o += nv * Self.vertexSize
        indices = d.subdata(in: d.startIndex + o ..< d.startIndex + o + ni * 2)
        measure()
        makeLimbs()
    }

    // MARK: Measurements taken once from the rest pose

    /// One side's limb directions at rest and which way its joints fold.
    struct Side {
        var armUp = Vec(), foreArm = Vec(), elbowAxis = Vec(), upperLength: Float = 0, foreLength: Float = 0
        /// The hand's own directions: `thumb` along a held bar, `fingers` away from the wrist, `palm` out of the palm.
        var thumb = Vec(), fingers = Vec(), palm = Vec()
        /// From the wrist to the middle of a held bar, and to the middle of a flat palm's contact patch.
        var grip = Vec(), heel = Vec()
        var thigh = Vec(), shin = Vec(), kneeAxis = Vec(), thighLength: Float = 0, shinLength: Float = 0
        var toe = Vec()                                    // which way the foot points
        var ankle = Vec(), ball = Vec()                    // the ankle and the toe joint, from the floor under the ankle
    }
    private(set) var sides = [Side(), Side()]

    private func measure() {
        for s in 0..<2 {
            let b = Bone.side(s)
            var m = Side()
            let sh = joint[b + Bone.upperArm1], el = joint[b + Bone.foreArm1], wr = joint[b + Bone.hand]
            m.armUp = (el - sh).unit; m.foreArm = (wr - el).unit
            m.upperLength = (el - sh).length; m.foreLength = (wr - el).length
            m.elbowAxis = m.armUp.cross(m.foreArm).unit
            func knuckle(_ f: Int) -> Vec { joint[b + Bone.fingers + f * 3] }
            m.fingers = ((knuckle(1) + knuckle(2) + knuckle(3) + knuckle(4)) / 4 - wr).unit
            m.thumb = (knuckle(1) - knuckle(4)).across(m.fingers).unit
            m.palm = s == 0 ? m.fingers.cross(m.thumb) : m.thumb.cross(m.fingers)
            let middle = (knuckle(1) + knuckle(2) + knuckle(3) + knuckle(4)) / 4 - wr
            m.grip = middle + m.palm * 2.65 - m.fingers * 0.7
            m.heel = middle * 0.45 + m.palm * 2.5
            let hip = joint[b + Bone.thigh1], kn = joint[b + Bone.shin1], an = joint[b + Bone.foot]
            m.thigh = (kn - hip).unit; m.shin = (an - kn).unit
            m.thighLength = (kn - hip).length; m.shinLength = (an - kn).length
            m.toe = ((toetip[s] - an) * Vec(1, 0, 1)).unit
            m.kneeAxis = m.toe.cross((an - hip).unit).unit
            m.ankle = Vec(0, an.y, 0)
            let ball = joint[b + Bone.toes]
            m.ball = Vec(ball.x - an.x, ball.y, ball.z - an.z)
            sides[s] = m
        }
    }

    // MARK: Rounded limbs

    /// The body as sixteen rounded limbs: they cast the soft shade, and frame the picture.
    struct Limb { var bone: Int; var a: Vec; var ra: Float; var b: Vec; var rb: Float; var end: Int }
    private(set) var limbs: [Limb] = []

    private func makeLimbs() {
        let j = joint
        var l = [Limb(bone: 0, a: j[Bone.side(0) + Bone.thigh1] * Vec(0.62, 1, 1), ra: 10.5, b: j[Bone.side(1) + Bone.thigh1] * Vec(0.62, 1, 1), rb: 10.5, end: 0),
                 Limb(bone: Bone.spine1, a: j[1] + Vec(0, -2, 1), ra: 11, b: j[3] + Vec(0, 2, 1), rb: 11.5, end: Bone.spine3),
                 Limb(bone: Bone.chest, a: Vec(8, 132, 0), ra: 10.8, b: Vec(-8, 132, 0), rb: 10.8, end: Bone.chest),
                 Limb(bone: Bone.head, a: Vec(0, 163, 4.5), ra: 7.6, b: Vec(0, 168.4, 4), rb: 7.8, end: Bone.head)]
        for (off, next, ra, rb) in [(Bone.upperArm1, Bone.foreArm1, Float(5.6), Float(4.2)), (Bone.foreArm1, Bone.hand, 4.4, 2.9)] {
            for s in 0..<2 { let b = Bone.side(s); l.append(Limb(bone: b + off, a: j[b + off], ra: ra, b: j[b + next], rb: rb, end: b + next)) }
        }
        for s in 0..<2 { let b = Bone.side(s); l.append(Limb(bone: b + Bone.hand, a: j[b + Bone.hand], ra: 3, b: j[b + Bone.fingers + 7], rb: 3.6, end: b + Bone.hand)) }
        for (off, next, ra, rb) in [(Bone.thigh1, Bone.shin1, Float(9), Float(6)), (Bone.shin1, Bone.foot, 5.8, 3.8)] {
            for s in 0..<2 { let b = Bone.side(s); l.append(Limb(bone: b + off, a: j[b + off], ra: ra, b: j[b + next], rb: rb, end: b + next)) }
        }
        for s in 0..<2 { let b = Bone.side(s); l.append(Limb(bone: b + Bone.foot, a: j[b + Bone.foot] + Vec(0, -5, -2), ra: 4, b: toetip[s] + Vec(0, 1, 0), rb: 3.2, end: b + Bone.toes)) }
        limbs = l
    }

    /// The outermost points of the skin around each bone at rest, enough to tell how far the body reaches in any pose.
    /// Worked out the first time it's needed, on whichever thread that is.
    var outline: [(bone: Int, at: Vec)] {
        outlineLock.lock(); defer { outlineLock.unlock() }
        if let outlined { return outlined }
        let l = farthest()
        outlined = l
        return l
    }
    private var outlined: [(bone: Int, at: Vec)]?
    private let outlineLock = NSLock()

    private func farthest() -> [(bone: Int, at: Vec)] {
        var ways: [Vec] = []
        for x in -1...1 { for y in -1...1 { for z in -1...1 where x != 0 || y != 0 || z != 0 { ways.append(Vec(Float(x), Float(y), Float(z)).unit) } } }
        var far = [Float](repeating: -.infinity, count: Bone.count * ways.count), spot = [Vec](repeating: Vec(), count: Bone.count * ways.count)
        vertices.withUnsafeBytes { d in
            for i in 0..<vertexCount {
                let o = i * Self.vertexSize, b = Int(d[o + 16])
                func s16(_ k: Int) -> Float { Float(d.loadUnaligned(fromByteOffset: o + k, as: Int16.self)) }
                let v = Vec(s16(0), s16(2), s16(4)) * (Self.scale / 32767) + Self.middle
                for (w, way) in ways.enumerated() {
                    let e = v.dot(way), k = b * ways.count + w
                    if e > far[k] { far[k] = e; spot[k] = v }
                }
            }
        }
        return spot.indices.filter { far[$0] > -.infinity }.map { ($0 / ways.count, spot[$0]) }
    }

    /// For each bone, the limbs it belongs to or joins (a limb doesn't shade its own skin).
    static let kin: [UInt32] = {
        var k = [UInt32](repeating: 0, count: Bone.count)
        func set(_ b: Int, _ l: [Int]) { k[b] = l.reduce(0) { $0 | (1 << UInt32($1)) } }
        set(Bone.pelvis, [0, 1, 10, 11]); set(Bone.spine1, [0, 1, 2]); set(Bone.spine2, [0, 1, 2]); set(Bone.spine3, [1, 2]); set(Bone.chest, [1, 2, 4, 5])
        set(Bone.neck1, [2, 3]); set(Bone.neck2, [2, 3]); set(Bone.head, [3])
        for s in 0..<2 {
            let b = Bone.side(s), ua = 4 + s, fa = 6 + s, h = 8 + s, th = 10 + s, sh = 12 + s, ft = 14 + s
            set(b + Bone.clavicle, [2, ua]); set(b + Bone.shoulder, [2, ua]); set(b + Bone.upperArm1, [2, ua]); set(b + Bone.upperArm2, [ua, fa])
            set(b + Bone.foreArm1, [ua, fa]); set(b + Bone.foreArm2, [fa, h]); set(b + Bone.hand, [fa, h])
            for f in 0..<15 { set(b + Bone.fingers + f, [fa, h]) }
            set(b + Bone.thigh1, [0, 1, th]); set(b + Bone.thigh2, [0, th, sh]); set(b + Bone.shin1, [th, sh]); set(b + Bone.shin2, [sh, ft])
            set(b + Bone.foot, [sh, ft]); set(b + Bone.toes, [sh, ft])
        }
        return k
    }()
}
