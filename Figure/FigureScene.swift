import Foundation

// Everything the graphics chip needs for one picture: the camera, the lights, the bones, the colors and the shapes that
// cast soft shade.

extension FigureBody {
    /// The body in use (the app's own; the tools and tests can set another).
    static var current: FigureBody? = shared
}

struct FigCamera {
    /// Where it looks, how far away it is and from which side: 0 is straight in front of the figure, −90 from its right
    /// (so it faces right), 180 from behind.
    var target = Vec(0, 88, 0)
    var distance: Float = 520
    var yaw: Float = -40
    var pitch: Float = 9
    static let angle: Float = 22                           // field of view, top to bottom

    var toEye: Vec {
        let y = rad(yaw), p = rad(pitch)
        return Vec(sin(y) * cos(p), sin(p), cos(y) * cos(p))
    }
    var eye: Vec { target + toEye * distance }

    /// World to screen.
    func clip(aspect: Float) -> Mat4 {
        let f = -toEye, r = f.cross(Vec(0, 1, 0)).unit, u = r.cross(f), e = eye
        let k = 1 / tan(rad(Self.angle) / 2)
        let near: Float = max(10, distance - 420), far = distance + 420
        let a = far / (far - near), b = -near * far / (far - near)
        func row(_ v: Vec, _ s: Float) -> SIMD4<Float> { SIMD4(v.x * s, v.y * s, v.z * s, -v.dot(e) * s) }
        let rx = row(r, k / aspect), ry = row(u, k), rf = row(f, 1)
        let rz = SIMD4<Float>(rf.x * a, rf.y * a, rf.z * a, rf.w * a + b)
        return Mat4(x: SIMD4(rx.x, ry.x, rz.x, rf.x), y: SIMD4(rx.y, ry.y, rz.y, rf.y), z: SIMD4(rx.z, ry.z, rz.z, rf.z), w: SIMD4(rx.w, ry.w, rz.w, rf.w))
    }
}

/// The colors for a light or dark screen.
struct FigLook {
    var dark = true
    var accent = SIMD3<Float>(0.2, 0.5, 1)
    /// The main muscle and the ones that help.
    var main = SIMD3<Float>(1.0, 0.24, 0.17)
    var help = SIMD3<Float>(0.22, 0.55, 1.0)

    /// Screen color to the light amounts the shader works with; the last number is gloss.
    private static func lin(_ r: Float, _ g: Float, _ b: Float, _ gloss: Float) -> SIMD4<Float> { SIMD4(pow(r, 2.2), pow(g, 2.2), pow(b, 2.2), gloss) }
    static func paint(_ c: SIMD3<Float>, _ gloss: Float) -> SIMD4<Float> { lin(c.x, c.y, c.z, gloss) }

    var cloth: [SIMD4<Float>] {
        let l = Self.lin
        return dark ? [l(0.79, 0.63, 0.53, 0.14), l(0.30, 0.33, 0.41, 0.05), l(0.30, 0.32, 0.38, 0.15), l(0.92, 0.92, 0.93, 0.1), l(0.22, 0.18, 0.16, 0.2), l(0.93, 0.93, 0.93, 0.5), l(0.90, 0.90, 0.92, 0.0), l(1, 1, 1, 0)]
                    : [l(0.80, 0.63, 0.52, 0.14), l(0.21, 0.24, 0.31, 0.05), l(0.17, 0.18, 0.22, 0.15), l(0.95, 0.95, 0.96, 0.1), l(0.19, 0.15, 0.13, 0.2), l(0.95, 0.95, 0.95, 0.5), l(0.94, 0.94, 0.96, 0.0), l(1, 1, 1, 0)]
    }
    var gear: [SIMD4<Float>] {
        let l = Self.lin
        let a = Self.paint(accent, 0.3)
        // frame, chrome, rubber, pad, accent, wood, cable, hub, wall, mat, light, belt, rail (quiet: there are many side by side)
        return dark ? [l(0.38, 0.39, 0.42, 0.35), l(0.78, 0.79, 0.81, 0.9), l(0.25, 0.26, 0.28, 0.25), l(0.29, 0.30, 0.34, 0.3), a, l(0.72, 0.56, 0.40, 0.1), l(0.66, 0.67, 0.70, 0.3), l(0.58, 0.59, 0.62, 0.6),
                       l(0.30, 0.31, 0.33, 0.0), l(0.24, 0.27, 0.33, 0.0), l(0.8, 0.8, 0.82, 0.2), l(0.20, 0.20, 0.22, 0.1), l(0.36, 0.37, 0.40, 0.1), l(1, 1, 1, 0), l(1, 1, 1, 0), l(1, 1, 1, 0)]
                    : [l(0.40, 0.41, 0.44, 0.35), l(0.72, 0.73, 0.76, 0.9), l(0.20, 0.21, 0.23, 0.25), l(0.22, 0.23, 0.27, 0.3), a, l(0.80, 0.65, 0.48, 0.1), l(0.32, 0.33, 0.36, 0.3), l(0.62, 0.63, 0.66, 0.6),
                       l(0.86, 0.86, 0.88, 0.0), l(0.62, 0.67, 0.76, 0.0), l(0.9, 0.9, 0.92, 0.2), l(0.24, 0.24, 0.26, 0.1), l(0.62, 0.63, 0.66, 0.1), l(1, 1, 1, 0), l(1, 1, 1, 0), l(1, 1, 1, 0)]
    }
}

struct FigScene {
    static let shapeLimit = 48
    static let uniformCount = 4 + 6 + 12 + 8 + 16 + shapeLimit * 2 + 1

    var uniforms = [SIMD4<Float>](repeating: SIMD4(repeating: 0), count: uniformCount)
    var bones: [SIMD4<Float>] = []
    var parts: [Mat4] = []
    /// How solid the weight plates at the left and right end are drawn.
    var plateFade: [Float] = [1, 1]

    // MARK: One picture

    /// - Parameters:
    ///   - main: how strongly each muscle shows as the main one, in the order they are stored in the body.
    ///   - help: the same for the muscles that help.
    ///   - pixels: how many the picture is high.
    init(_ body: FigureBody, _ st: FigState, gear: FigGear, camera: FigCamera, aspect: Float, look: FigLook, main: [Float], help: [Float], floor: Vec, pixels: Float) {
        // Bones as turn + shift pairs (dual quaternions).
        bones.reserveCapacity(Bone.count * 2)
        for b in 0..<Bone.count {
            let q = st.turn[b].unit, t = st.joint[b] - q * body.joint[b]
            let d = Quat(v: SIMD4(t.x, t.y, t.z, 0)) * q
            bones.append(q.v); bones.append(d.v * 0.5)
        }
        parts = gear.parts.map { $0(st) }

        var shapes: [SIMD4<Float>] = []
        for l in body.limbs {
            let a = st.place(l.a, on: l.bone, body), b = st.place(l.b, on: l.end, body)
            shapes.append(SIMD4(a.x, a.y, a.z, l.ra)); shapes.append(SIMD4(b.x, b.y, b.z, l.rb))
        }
        let bodyShapes = body.limbs.count
        for s in gear.solids where shapes.count < Self.shapeLimit * 2 {
            let m = parts[s.part]
            switch s.shape {
            case .rod(let a, let b, let r):
                let p = m.point(a), q = m.point(b), l = (q - p).length
                guard r > 1, r * max(l, r) > 30 else { continue }
                // A plate is a wide disc: stand in a ball a little smaller than it.
                if r > l { let c = (p + q) / 2; shapes.append(SIMD4(c.x, c.y, c.z, r * 0.55)); shapes.append(SIMD4(c.x, c.y, c.z, r * 0.55)); continue }
                shapes.append(SIMD4(p.x, p.y, p.z, r)); shapes.append(SIMD4(q.x, q.y, q.z, r))
            case .box(let h, let t):
                let sizes = [(h.x, Vec(1, 0, 0)), (h.y, Vec(0, 1, 0)), (h.z, Vec(0, 0, 1))].sorted { $0.0 > $1.0 }
                let r = min(sizes[1].0, sizes[2].0 * 2.2), l = max(0, sizes[0].0 - r)
                guard sizes[0].0 * r > 40 else { continue }
                let d = m.direction(t * sizes[0].1) * l, c = m.point(s.center)
                shapes.append(SIMD4(c.x - d.x, c.y - d.y, c.z - d.z, r)); shapes.append(SIMD4(c.x + d.x, c.y + d.y, c.z + d.z, r))
            }
        }

        let m = camera.clip(aspect: aspect), eye = camera.eye
        uniforms[0] = m.x; uniforms[1] = m.y; uniforms[2] = m.z; uniforms[3] = m.w
        uniforms[4] = SIMD4(eye.x, eye.y, eye.z, floor.z)
        // The lights follow the camera halfway, so the figure is well lit from every side without the light looking glued on.
        let ky = rad(camera.yaw * 0.75 + 38), key = Vec(sin(ky) * 0.62, 0.86, cos(ky) * 0.62).unit
        let fy = rad(camera.yaw - 55), fill = Vec(sin(fy), 0.25, cos(fy)).unit
        uniforms[5] = SIMD4(key.x, key.y, key.z, look.dark ? 0.86 : 0.80)
        uniforms[6] = SIMD4(fill.x, fill.y, fill.z, look.dark ? 0.26 : 0.24)
        uniforms[7] = look.dark ? SIMD4(0.34, 0.355, 0.38, 0.30) : SIMD4(0.42, 0.43, 0.45, 0.16)
        uniforms[8] = look.dark ? SIMD4(0.10, 0.10, 0.115, floor.x) : SIMD4(0.20, 0.195, 0.19, floor.x)
        uniforms[9] = SIMD4(Float(bodyShapes), Float(shapes.count / 2), floor.y, look.dark ? 0.95 : 0.62)
        for i in 0..<FigureBody.muscles { uniforms[10 + i / 2][(i % 2) * 2] = main[i]; uniforms[10 + i / 2][(i % 2) * 2 + 1] = help[i] }
        uniforms[20] = FigLook.paint(look.main, look.dark ? 0.94 : 0.92)
        uniforms[21] = FigLook.paint(look.help, look.dark ? 0.90 : 0.86)
        for (i, c) in look.cloth.enumerated() { uniforms[22 + i] = c }
        for (i, c) in look.gear.enumerated() { uniforms[30 + i] = c }
        for (i, c) in shapes.enumerated() { uniforms[46 + i] = c }
        // How big a pixel is one centimeter in front of the camera.
        let zoom = Vec(m.x.y, m.y.y, m.z.y).length
        uniforms[Self.uniformCount - 1] = SIMD4(2 / max(1, pixels * zoom), 0, 0, 0)

        // A weight plate that would hide the body goes see-through, only as long as it does.
        for side in 0..<2 where !gear.plates[side].isEmpty {
            guard let disc = gear.discs[side] else { continue }
            let c = parts[disc.part].point(disc.center), n = parts[disc.part].direction(Vec(1, 0, 0)).unit
            var hidden: Float = 0, all: Float = 0
            for l in 0..<bodyShapes {
                for t in [Float(0.15), 0.5, 0.85] {
                    let a = shapes[l * 2], b = shapes[l * 2 + 1], p4 = a + (b - a) * t
                    let p = Vec(p4.x, p4.y, p4.z), ray = p - eye, weight = p4.w
                    all += weight
                    let across = ray.dot(n)
                    guard abs(across) > 0.01 else { continue }
                    let k = (c - eye).dot(n) / across
                    guard k > 0, k < 1 else { continue }
                    let miss = (eye + ray * k - c).length
                    hidden += weight * (1 - ramp(miss, disc.radius - 4, disc.radius + 4))
                }
            }
            plateFade[side] = 1 - 0.72 * ramp(hidden / all, 0.03, 0.12)
        }
    }
}
