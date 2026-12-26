import Foundation

// Gym equipment, built from solid rounded parts. Everything that moves (a bar in the hands, a cable, a weight stack)
// is placed from where the hands and feet really are, so it always meets them.

/// Where a part is: a turn, a scale and a place.
struct Mat4 {
    var x = SIMD4<Float>(1, 0, 0, 0), y = SIMD4<Float>(0, 1, 0, 0), z = SIMD4<Float>(0, 0, 1, 0), w = SIMD4<Float>(0, 0, 0, 1)
    static let same = Mat4()

    init() {}
    init(x: SIMD4<Float>, y: SIMD4<Float>, z: SIMD4<Float>, w: SIMD4<Float>) { self.x = x; self.y = y; self.z = z; self.w = w }
    init(_ ax: Vec, _ ay: Vec, _ az: Vec, at o: Vec) {
        x = SIMD4(ax.x, ax.y, ax.z, 0); y = SIMD4(ay.x, ay.y, ay.z, 0); z = SIMD4(az.x, az.y, az.z, 0); w = SIMD4(o.x, o.y, o.z, 1)
    }
    init(_ q: Quat, at o: Vec) { self.init(q * Vec(1, 0, 0), q * Vec(0, 1, 0), q * Vec(0, 0, 1), at: o) }

    /// x along a direction, y as close to up as it can be.
    static func along(_ dir: Vec, at o: Vec, up: Vec = Vec(0, 1, 0)) -> Mat4 {
        let a = dir.unit
        var b = up.across(a)
        b = b.length < 0.05 ? Vec(0, 0, 1).across(a).unit : b.unit
        return Mat4(a, b, a.cross(b), at: o)
    }
    /// A unit rod (0 to 1 along x) stretched between two points.
    static func span(_ a: Vec, _ b: Vec) -> Mat4 {
        let l = max(0.01, (b - a).length)
        var m = along(b - a, at: a)
        m.x *= l
        return m
    }
    static func move(_ o: Vec) -> Mat4 { Mat4(.none, at: o) }

    func point(_ p: Vec) -> Vec { let r = x * p.x + y * p.y + z * p.z + w; return Vec(r.x, r.y, r.z) }
    func direction(_ p: Vec) -> Vec { let r = x * p.x + y * p.y + z * p.z; return Vec(r.x, r.y, r.z) }
}

final class FigGear {
    enum Material: Int { case frame, chrome, rubber, pad, accent, wood, cable, hub, wall, mat, light, belt, rail
        var plain: String {
            switch self {
            case .chrome: "bar"
            case .rubber: "weight"
            case .pad: "bench or pad"
            case .accent: "handle"
            case .wood: "box"
            case .cable: "cable"
            case .wall: "wall"
            case .mat: "mat"
            case .belt: "strap"
            case .frame, .hub, .light, .rail: "equipment"
            }
        }
    }

    struct Vertex { var px, py, pz, nx, ny, nz: Float; var tag: UInt32 }

    /// A simple solid for each part, so the checks can tell when a body goes into the equipment.
    struct Solid {
        enum Shape { case box(Vec, Quat), rod(Vec, Vec, Float) }     // half size and turn; ends and radius
        var shape: Shape
        var center: Vec
        var part: Int
        var material: Material
        /// Whether the picture has to show all of it (not for a tall tower or a wall).
        var framed = true
    }

    private(set) var vertices: [Vertex] = []
    private(set) var indices: [UInt32] = []
    /// Index ranges of the weight plates at the left and right end of a bar: they turn see-through when they'd
    /// block the view.
    private(set) var plates: [[Range<Int>]] = [[], []]
    private(set) var discs: [(part: Int, center: Vec, radius: Float)?] = [nil, nil]
    private(set) var parts: [(FigState) -> Mat4] = [{ _ in .same }]
    private(set) var solids: [Solid] = []

    private var part = 0
    private var paint = Material.frame
    private var plateSide: Int?
    private var quiet = false
    private var backdrop = false
    /// How thick a round bar or cable is while it's being added; 0 for everything else.
    private var thin: Float = 0

    // MARK: Building

    /// Everything added inside moves with `place`.
    @discardableResult
    func moving(_ place: @escaping (FigState) -> Mat4, _ build: () -> Void) -> Int {
        let was = part
        parts.append(place)
        part = parts.count - 1
        build()
        let made = part
        part = was
        return made
    }

    func with(_ m: Material, _ build: () -> Void) { let was = paint; paint = m; build(); paint = was }
    /// Things that may run out of the picture.
    func behind(_ build: () -> Void) { let was = backdrop; backdrop = true; build(); backdrop = was }
    /// Things worn on the body, which the checks shouldn't report as touching it.
    func unsolid(_ build: () -> Void) { let was = quiet; quiet = true; build(); quiet = was }

    private func add(_ p: [Vec], _ n: [Vec], _ tris: [Int]) {
        let base = UInt32(vertices.count), tag = UInt32(part) | UInt32(paint.rawValue) << 8 | UInt32(min(thin, 9) * 100) << 16
        for i in p.indices { vertices.append(Vertex(px: p[i].x, py: p[i].y, pz: p[i].z, nx: n[i].x, ny: n[i].y, nz: n[i].z, tag: tag)) }
        let from = indices.count
        indices += tris.map { base + UInt32($0) }
        if let s = plateSide { plates[s].append(from..<indices.count) }
    }

    /// A box with rounded edges.
    func box(_ center: Vec, _ size: Vec, round: Float = 1, turn: Quat = .none) {
        let h = size / 2
        let r = min(round, min(h.x, min(h.y, h.z)) * 0.98)
        let steps: [Float] = [-45, -22.5, 0, 0, 22.5, 45]
        let far: [Float] = [-1, -1, -1, 1, 1, 1]
        let faces: [(Vec, Vec, Vec)] = [(Vec(1, 0, 0), Vec(0, 1, 0), Vec(0, 0, 1)), (Vec(-1, 0, 0), Vec(0, 0, 1), Vec(0, 1, 0)),
                                        (Vec(0, 1, 0), Vec(0, 0, 1), Vec(1, 0, 0)), (Vec(0, -1, 0), Vec(1, 0, 0), Vec(0, 0, 1)),
                                        (Vec(0, 0, 1), Vec(1, 0, 0), Vec(0, 1, 0)), (Vec(0, 0, -1), Vec(0, 1, 0), Vec(1, 0, 0))]
        var p: [Vec] = [], n: [Vec] = [], t: [Int] = []
        for (f, u, v) in faces {
            let o = p.count
            for i in 0..<6 {
                for j in 0..<6 {
                    let d = (f + u * tan(rad(steps[i])) + v * tan(rad(steps[j]))).unit
                    let core = f * (abs(f.dot(h)) - r) + u * (far[i] * (abs(u.dot(h)) - r)) + v * (far[j] * (abs(v.dot(h)) - r))
                    p.append(center + turn * (core + d * r)); n.append(turn * d)
                }
            }
            for i in 0..<5 {
                for j in 0..<5 {
                    let a = o + i * 6 + j
                    t += [a, a + 6, a + 7, a, a + 7, a + 1]
                }
            }
        }
        add(p, n, t)
        if !quiet { solids.append(Solid(shape: .box(h, turn), center: center, part: part, material: paint, framed: !backdrop)) }
    }

    /// Spins an outline (distance from the axis, position along it) around an axis. Corners sharper than 35° stay sharp.
    func lathe(_ outline: [(Float, Float)], at o: Vec, along axis: Vec, sides: Int = 28) {
        let a = axis.unit
        let u = (abs(a.y) < 0.9 ? Vec(0, 1, 0) : Vec(0, 0, 1)).across(a).unit, v = a.cross(u)
        var p: [Vec] = [], n: [Vec] = [], t: [Int] = []
        var normals: [(Float, Float)] = []
        for k in 0..<(outline.count - 1) {
            let dr = outline[k + 1].0 - outline[k].0, dy = outline[k + 1].1 - outline[k].1
            let l = max(1e-5, (dr * dr + dy * dy).squareRoot())
            normals.append((dy / l, -dr / l))
        }
        for k in normals.indices {
            func blend(_ j: Int) -> (Float, Float) {
                guard normals.indices.contains(j) else { return normals[k] }
                let d = normals[k].0 * normals[j].0 + normals[k].1 * normals[j].1
                guard d > 0.82 else { return normals[k] }
                let r = normals[k].0 + normals[j].0, y = normals[k].1 + normals[j].1, l = max(1e-5, (r * r + y * y).squareRoot())
                return (r / l, y / l)
            }
            let n0 = blend(k - 1), n1 = blend(k + 1)
            let base = p.count
            for i in 0...sides {
                let th = Float(i) / Float(sides) * 2 * .pi
                let d = u * cos(th) + v * sin(th)
                p.append(o + a * outline[k].1 + d * outline[k].0); n.append((d * n0.0 + a * n0.1).unit)
                p.append(o + a * outline[k + 1].1 + d * outline[k + 1].0); n.append((d * n1.0 + a * n1.1).unit)
            }
            for i in 0..<sides {
                let q = base + i * 2
                t += [q, q + 2, q + 3, q, q + 3, q + 1]
            }
        }
        add(p, n, t)
    }

    /// A round bar with softened ends.
    func rod(_ a: Vec, _ b: Vec, _ r: Float, sides: Int = 18) {
        let l = (b - a).length, e = min(r * 0.35, l * 0.3)
        thin = r; defer { thin = 0 }
        lathe([(0, 0), (r - e, 0), (r - e * 0.3, e * 0.3), (r, e), (r, l - e), (r - e * 0.3, l - e * 0.3), (r - e, l), (0, l)], at: a, along: b - a, sides: sides)
        if !quiet { solids.append(Solid(shape: .rod(a, b, r), center: (a + b) / 2, part: part, material: paint, framed: !backdrop)) }
    }

    /// A bent bar through several points, with rounded corners.
    func tube(_ pts: [Vec], _ r: Float, bend: Float = 5, sides: Int = 14) {
        guard pts.count > 1 else { return }
        thin = r; defer { thin = 0 }
        var path: [Vec] = [pts[0]]
        for i in 1..<(pts.count - 1) {
            let a = pts[i - 1], b = pts[i], c = pts[i + 1]
            let cut = min(bend, min((b - a).length, (c - b).length) * 0.45)
            let p0 = b + (a - b).unit * cut, p2 = b + (c - b).unit * cut
            for k in 0...6 { let t = Float(k) / 6; path.append(mix(mix(p0, b, t), mix(b, p2, t), t)) }
        }
        path.append(pts[pts.count - 1])
        var p: [Vec] = [], n: [Vec] = [], t: [Int] = []
        var side = Vec(0, 1, 0)
        for i in path.indices {
            let d = (path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)]).unit
            side = side.across(d)
            if side.length < 0.05 { side = (abs(d.x) < 0.8 ? Vec(1, 0, 0) : Vec(0, 0, 1)).across(d) }
            side = side.unit
            let other = d.cross(side)
            for k in 0...sides {
                let th = Float(k) / Float(sides) * 2 * .pi
                let o = side * cos(th) + other * sin(th)
                p.append(path[i] + o * r); n.append(o)
            }
        }
        for i in 0..<(path.count - 1) {
            for k in 0..<sides {
                let a = i * (sides + 1) + k, b = a + sides + 1
                t += [a, a + 1, b + 1, a, b + 1, b]
            }
        }
        for (end, d) in [(0, (path[0] - path[1]).unit), (path.count - 1, (path[path.count - 1] - path[path.count - 2]).unit)] {
            let c = p.count
            p.append(path[end]); n.append(d)
            for k in 0...sides { p.append(p[end * (sides + 1) + k]); n.append(d) }
            for k in 0..<sides { t += end == 0 ? [c, c + 2 + k, c + 1 + k] : [c, c + 1 + k, c + 2 + k] }
        }
        add(p, n, t)
        if !quiet { for i in 1..<pts.count { solids.append(Solid(shape: .rod(pts[i - 1], pts[i], r), center: (pts[i - 1] + pts[i]) / 2, part: part, material: paint, framed: !backdrop)) } }
    }

    /// A flat strap all the way round, like a belt: points around the middle of its outside, and how tall it is.
    func belt(_ pts: [Vec], tall: Float, thick: Float = 0.7) {
        var c = Vec()
        for q in pts { c += q / Float(pts.count) }
        var p: [Vec] = [], n: [Vec] = [], t: [Int] = []
        let sky = Vec(0, 1, 0)
        for i in pts.indices {
            let q = pts[i], before = pts[(i + pts.count - 1) % pts.count], after = pts[(i + 1) % pts.count]
            let along = (after - before).unit
            var out = sky.across(q - c).unit
            out = sky.across(out - along * out.dot(along)).unit
            let up = sky * (tall / 2), soft = sky * (tall / 2 - 0.4), inward = out * -thick
            let low = q - up, high = q + up
            p.append(low + inward); n.append(-sky)
            p.append(low); n.append((out - sky).unit)
            p.append(q - soft); n.append(out)
            p.append(q + soft); n.append(out)
            p.append(high); n.append((out + sky).unit)
            p.append(high + inward); n.append(sky)
        }
        for i in pts.indices {
            let a = i * 6, b = ((i + 1) % pts.count) * 6
            for k in 0..<5 { t += [a + k, b + k, b + k + 1, a + k, b + k + 1, a + k + 1] }
        }
        add(p, n, t)
    }

    /// A round weight plate with a raised rim and a steel hub, `o` at the middle of its thickness.
    func plate(_ o: Vec, along axis: Vec, _ r: Float, _ thick: Float) {
        let h = thick / 2, a = axis.unit
        with(.rubber) {
            lathe([(2.6, -h * 0.7), (r * 0.30, -h * 0.7), (r * 0.34, -h * 0.35), (r * 0.76, -h * 0.35), (r * 0.80, -h), (r * 0.96, -h), (r, -h * 0.7),
                   (r, h * 0.7), (r * 0.96, h), (r * 0.80, h), (r * 0.76, h * 0.35), (r * 0.34, h * 0.35), (r * 0.30, h * 0.7), (2.6, h * 0.7)], at: o, along: a, sides: 44)
        }
        with(.hub) { lathe([(2.55, -h * 0.75), (r * 0.17, -h * 0.75), (r * 0.17 + 0.3, -h * 0.66), (r * 0.17 + 0.3, h * 0.66), (r * 0.17, h * 0.75), (2.55, h * 0.75)], at: o, along: a, sides: 28) }
        if !quiet { solids.append(Solid(shape: .rod(o - a * h, o + a * h, r), center: o, part: part, material: .rubber)) }
        if let s = plateSide, discs[s] == nil { discs[s] = (part, o, r) }
    }

    private func plated(_ side: Int, _ build: () -> Void) { plateSide = side; build(); plateSide = nil }

    // MARK: Free weights

    /// Where a bar held in both hands is. Its own x runs to the figure's left.
    static func bar(_ st: FigState) -> Mat4 { .along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2) }

    /// A bar that rests on the body at a point of the rest pose.
    static func resting(on bone: Int, at p: Vec) -> (FigState) -> Mat4 {
        { st in
            guard let b = FigureBody.current else { return .same }
            return Mat4(st.turn[bone], at: st.place(p, on: bone, b))
        }
    }

    func barbell(plate r: Float = 21, second: Float? = nil, sleeve: Float = 60, place: @escaping (FigState) -> Mat4 = FigGear.bar) {
        moving(place) {
            with(.chrome) { rod(Vec(-sleeve, 0, 0), Vec(sleeve, 0, 0), 1.35, sides: 20) }
            for (i, s) in [Float(1), -1].enumerated() {
                let x = Vec(s, 0, 0)
                with(.hub) { rod(x * sleeve, x * (sleeve + 1.6), 3.4, sides: 24) }
                plated(i) {
                    let was = quiet; quiet = true
                    with(.chrome) { rod(x * (sleeve + 1.6), x * (sleeve + (second == nil ? 13 : 16)), 2.45, sides: 20) }
                    quiet = was
                    plate(x * (sleeve + 4.2), along: x, r, 4.6)
                    if let second { plate(x * (sleeve + 8.6), along: x, second, 3.4) }
                    with(.accent) { rod(x * (sleeve + (second == nil ? 6.9 : 10.7)), x * (sleeve + (second == nil ? 9.1 : 12.9)), 3.3, sides: 24) }
                }
            }
        }
    }

    /// The angled curl bar.
    func curlBar(plate r: Float = 11) {
        moving({ st in .along(st.grip[0] - st.grip[1], at: (st.grip[0] + st.grip[1]) / 2, up: st.gripPalm[0] + st.gripPalm[1]) }) {
            with(.chrome) {
                tube([Vec(-44, 0, 0), Vec(-30, 0, 0), Vec(-22, 2.4, 0), Vec(-12, -2.4, 0), Vec(-5, 0, 0), Vec(5, 0, 0), Vec(12, -2.4, 0),
                      Vec(22, 2.4, 0), Vec(30, 0, 0), Vec(44, 0, 0)], 1.35, bend: 2.5)
            }
            for (i, s) in [Float(1), -1].enumerated() {
                let x = Vec(s, 0, 0)
                plated(i) {
                    plate(x * 38, along: x, r, 3.6)
                    with(.accent) { rod(x * 40.2, x * 42.2, 2.7, sides: 20) }
                }
            }
        }
    }

    /// A round-headed dumbbell, handle along x.
    private func dumbbellShape(_ r: Float, _ head: Float) {
        with(.chrome) { rod(Vec(-7.2, 0, 0), Vec(7.2, 0, 0), 1.45, sides: 18) }
        for s in [Float(1), -1] {
            with(.rubber) {
                lathe([(0, 0), (r * 0.62, 0), (r * 0.68, 0.5), (r * 0.94, 0.7), (r, 1.4), (r, head - 1.4), (r * 0.94, head - 0.7), (r * 0.68, head - 0.5), (r * 0.62, head - 0.9), (0, head - 0.9)],
                      at: Vec(s * 6.9, 0, 0), along: Vec(s, 0, 0), sides: 30)
            }
            with(.hub) { lathe([(0, 0), (r * 0.6, 0), (r * 0.6, 0.35), (0, 0.35)], at: Vec(s * (6.9 + head - 0.95), 0, 0), along: Vec(s, 0, 0), sides: 26) }
            solids.append(Solid(shape: .rod(Vec(s * 6.9, 0, 0), Vec(s * (6.9 + head), 0, 0), r), center: Vec(s * (6.9 + head / 2), 0, 0), part: part, material: .rubber))
        }
    }

    /// One dumbbell in each listed hand (0 left, 1 right).
    func dumbbells(_ hands: [Int] = [0, 1], size r: Float = 5.6, head: Float = 6.4) {
        for s in hands { moving({ st in .along(st.gripAxis[s], at: st.grip[s], up: st.gripPalm[s]) }) { dumbbellShape(r, head) } }
    }

    /// One heavy dumbbell held on end between both hands, under its top head.
    func uprightDumbbell(_ place: @escaping (FigState) -> Mat4) {
        moving(place) { dumbbellShape(7.6, 7.4) }
    }

    func kettlebell(_ place: @escaping (FigState) -> Mat4) {
        moving(place) {
            with(.rubber) {
                let r: Float = 8.6
                lathe((0...14).map { i in let a = Float(i) / 14 * .pi; return (max(0, sin(a)) * r, -cos(a) * r) }.map { ($0.0, max($0.1, -7.6)) }, at: Vec(0, -14.5, 0), along: Vec(0, 1, 0), sides: 32)
                tube([Vec(-5.4, -8.2, 0), Vec(-7.0, -2.2, 0), Vec(-4.4, 0, 0), Vec(4.4, 0, 0), Vec(7.0, -2.2, 0), Vec(5.4, -8.2, 0)], 1.6, bend: 3)
            }
            solids.append(Solid(shape: .rod(Vec(0, -14.5, 0), Vec(0, -14.4, 0), 8.6), center: Vec(0, -14.5, 0), part: part, material: .rubber))
        }
    }

    func ball(_ c: Vec, _ r: Float) {
        with(.rubber) {
            lathe((0...18).map { i in let a = Float(i) / 18 * .pi; return (max(0, sin(a)) * r, -cos(a) * r) }, at: c, along: Vec(1, 0, 0), sides: 34)
            solids.append(Solid(shape: .rod(c, c + Vec(0.1, 0, 0), r), center: c, part: part, material: .rubber))
        }
    }

    // MARK: Cables

    /// A cable from a fixed point to something that moves.
    func cable(from a: Vec, to end: @escaping (FigState) -> Vec, _ r: Float = 0.42) {
        moving({ st in .span(a, end(st)) }) { with(.cable) { rod(Vec(0, 0, 0), Vec(1, 0, 0), r, sides: 10) } }
    }

    func pulley(_ at: Vec, facing: Vec = Vec(1, 0, 0), _ r: Float = 4.2) {
        let a = facing.unit
        unsolid {
            with(.hub) { lathe([(0, -1.2), (r, -1.2), (r + 0.5, -0.9), (r - 0.7, 0), (r + 0.5, 0.9), (r, 1.2), (0, 1.2)], at: at, along: a, sides: 26) }
            with(.accent) { lathe([(0, -1.6), (1.3, -1.6), (1.3, 1.6), (0, 1.6)], at: at, along: a, sides: 18) }
        }
    }

    /// A cable column with its weight stack. `front` is the way it faces; the stack rises by however much cable is
    /// pulled out.
    func tower(at base: Vec, height: Float = 196, arm: Vec, pulled: @escaping (FigState) -> Float, facing: Vec = Vec(0, 0, -1), wide: Float = 34) {
        let f = facing.unit, side = Vec(0, 1, 0).cross(f).unit
        let q = Quat.from(Vec(0, 0, 1), to: f)
        for s in [Float(-1), 1] {
            box(base + side * (s * wide / 2) + Vec(0, height / 2, 0), Vec(5, height, 7), round: 1.2, turn: q)
            box(base + side * (s * wide / 2) + f * 10 + Vec(0, 2, 0), Vec(6, 4, 46), round: 1.5, turn: q)
        }
        box(base + Vec(0, height - 3, 0), Vec(wide + 5, 6, 8), round: 1.4, turn: q)
        box(base + Vec(0, 5, 0), Vec(wide, 5, 8), round: 1.4, turn: q)
        with(.rail) {
            for s in [Float(-1), 1] { rod(base + side * (s * 9) + Vec(0, 7, 0), base + side * (s * 9) + Vec(0, height - 6, 0), 1.1, sides: 14) }
        }
        let rest = 6, lifted = 4
        for k in 0..<rest { with(.rubber) { box(base + Vec(0, 10.2 + Float(k) * 4.4, 0), Vec(wide - 8, 4.0, 9.5), round: 0.8, turn: q) } }
        moving({ st in .move(Vec(0, max(0, min(height - 70, pulled(st))), 0)) }) {
            for k in 0..<lifted { with(.rubber) { box(base + Vec(0, 10.2 + Float(rest + k) * 4.4, 0), Vec(wide - 8, 4.0, 9.5), round: 0.8, turn: q) } }
            with(.accent) { box(base + f * 5.4 + Vec(0, 10.2 + Float(rest) * 4.4, 0), Vec(3.2, 1.6, 2.2), round: 0.6, turn: q) }
            with(.rail) { rod(base + Vec(0, 10.2 + Float(rest + lifted) * 4.4, 0), base + Vec(0, 12.2 + Float(rest + lifted) * 4.4, 0), 0.9) }
        }
        moving({ st in .span(base + Vec(0, 56 + max(0, min(height - 70, pulled(st))), 0), base + Vec(0, height - 8, 0)) }) {
            with(.rail) { rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.4, sides: 8) }
        }
        // The arm that carries the pulley toward the person.
        let hub = base + Vec(0, arm.y, 0)
        if ((arm - hub) * Vec(1, 0, 1)).length > 5 {
            box((arm + hub) / 2 + Vec(0, 0, 0), Vec(5, 5, ((arm - hub) * Vec(1, 0, 1)).length), round: 1.2, turn: Quat.from(Vec(0, 0, 1), to: ((arm - hub) * Vec(1, 0, 1)).unit))
        }
        pulley(arm, facing: side)
    }

    /// A single hand grip on a cable: a padded handle with its strap back to the cable's end.
    func handle(_ s: Int, reachBack: Float = 7) {
        moving({ st in .along(st.gripAxis[s], at: st.grip[s], up: st.gripPalm[s]) }) {
            with(.accent) { rod(Vec(-6.3, 0, 0), Vec(6.3, 0, 0), 1.55, sides: 18) }
        }
    }

    /// A straight attachment held in both hands.
    func shortBar(half: Float = 24) {
        moving(FigGear.bar) {
            with(.chrome) { rod(Vec(-half, 0, 0), Vec(half, 0, 0), 1.35, sides: 18) }
            for s in [Float(-1), 1] { with(.accent) { unsolid { rod(Vec(s * (half - 13), 0, 0), Vec(s * half, 0, 0), 1.6, sides: 18) } } }
        }
    }

    // MARK: Benches and stands

    private func pad(_ c: Vec, _ size: Vec, turn: Quat = .none) { with(.pad) { box(c, size, round: 2.6, turn: turn) } }

    /// A flat bench along z, its top at `top`, from `z0` (head end) to `z1`.
    func flatBench(top: Float = 44, from z0: Float, to z1: Float, wide: Float = 29) {
        let l = z1 - z0, m = (z0 + z1) / 2
        pad(Vec(0, top - 3.4, m), Vec(wide, 6.8, l))
        box(Vec(0, top - 9.2, m), Vec(7, 5, l * 0.86), round: 1.2)
        for z in [z0 + l * 0.14, z1 - l * 0.14] {
            box(Vec(0, (top - 9) / 2, z), Vec(6, top - 9, 6), round: 1.2)
            box(Vec(0, 2.2, z), Vec(44, 4.4, 6), round: 1.4)
        }
    }

    /// The two posts that hold the bar over a bench.
    func uprights(z: Float, height: Float, hook: Float, apart: Float = 52) {
        for s in [Float(-1), 1] {
            box(Vec(s * apart, height / 2, z), Vec(6, height, 6), round: 1.2)
            box(Vec(s * apart, 2.2, z + 6), Vec(6, 4.4, 44), round: 1.4)
            with(.accent) {
                box(Vec(s * apart, hook - 3.2, z + 5.4), Vec(5, 2.4, 7), round: 0.8)
                box(Vec(s * apart, hook - 0.6, z + 8.4), Vec(5, 5.6, 1.8), round: 0.7)
            }
        }
        box(Vec(0, 16, z), Vec(apart * 2, 5, 5), round: 1.2)
    }

    /// A bench whose back is raised by `angle`: the seat's back edge is at (y, z) `hinge`; the back runs up from it
    /// toward −z.
    func inclineBench(angle: Float, hinge: Vec, back: Float = 78, seat: Float = 34, seatTilt: Float = 8, wide: Float = 29) {
        let up = Vec(0, sin(rad(angle)), -cos(rad(angle))), out = Vec(0, cos(rad(angle)), sin(rad(angle)))
        let q = Quat(angle - 0, about: Vec(1, 0, 0))
        pad(hinge + up * (back / 2) - out * 3.4, Vec(wide, 6.8, back), turn: q)
        let sq = Quat(-seatTilt, about: Vec(1, 0, 0))
        let fwd = Vec(0, sin(rad(seatTilt)), cos(rad(seatTilt))), sup = Vec(0, cos(rad(seatTilt)), -sin(rad(seatTilt)))
        pad(hinge + fwd * (seat / 2 + 2) - sup * 3.4, Vec(wide + 1, 6.8, seat), turn: sq)
        let foot = hinge.z + seat * 0.75, rear = hinge.z - cos(rad(angle)) * back * 0.55
        box(Vec(0, 2.2, foot), Vec(44, 4.4, 6), round: 1.4)
        box(Vec(0, 2.2, rear), Vec(44, 4.4, 6), round: 1.4)
        box(Vec(0, 7, (foot + rear) / 2), Vec(6, 5, foot - rear), round: 1.2)
        let s0 = hinge + fwd * (seat * 0.55) - sup * 7
        box(Vec(0, s0.y / 2 + 2, s0.z), Vec(6, max(4, s0.y - 4), 6), round: 1.2)
        let b0 = hinge + up * (back * 0.55) - out * 7.5
        strut(Vec(0, 8, rear + 2), b0, 5)
    }

    /// A square strut between two points.
    func strut(_ a: Vec, _ b: Vec, _ t: Float = 5) {
        let d = b - a
        box((a + b) / 2, Vec(t, t, d.length), round: 1.1, turn: Quat.frame(Vec(0, 0, 1), Vec(1, 0, 0), to: d.unit, abs(d.unit.x) > 0.95 ? Vec(0, 0, 1) : Vec(1, 0, 0)))
    }

    func roller(_ c: Vec, half: Float, _ r: Float = 5.2) {
        with(.pad) { rod(c - Vec(half, 0, 0), c + Vec(half, 0, 0), r, sides: 26) }
    }

    /// A pull-up bar on a free-standing frame.
    func pullUpBar(y: Float, z: Float, apart: Float = 66) {
        with(.chrome) { rod(Vec(-apart, y, z), Vec(apart, y, z), 1.6, sides: 20) }
        for s in [Float(-1), 1] {
            box(Vec(s * apart, y / 2 + 1, z), Vec(6, y + 6, 6), round: 1.3)
            box(Vec(s * apart, 2.2, z), Vec(6, 4.4, 70), round: 1.5)
        }
        box(Vec(0, 2.2, z - 32), Vec(apart * 2, 4.4, 6), round: 1.4)
    }

    /// Two parallel bars at `y`, `apart` from the middle.
    func dipBars(y: Float, apart: Float = 27, from z0: Float = -26, to z1: Float = 26) {
        for s in [Float(-1), 1] {
            with(.chrome) { rod(Vec(s * apart, y, z0), Vec(s * apart, y, z1), 1.7, sides: 20) }
            with(.accent) { unsolid { rod(Vec(s * apart, y, -9), Vec(s * apart, y, 9), 1.95, sides: 20) } }
            for z in [z0 + 3, z1 - 3] { box(Vec(s * (apart + 6), y / 2 - 1, z), Vec(5, y - 2, 5), round: 1.2); box(Vec(s * (apart + 3), y - 3.4, z), Vec(9, 3.4, 5), round: 1) }
            box(Vec(s * (apart + 6), 2.2, (z0 + z1) / 2), Vec(6, 4.4, z1 - z0 + 24), round: 1.5)
        }
        box(Vec(0, 2.2, z0 - 9), Vec(apart * 2 + 12, 4.4, 6), round: 1.4)
    }

    func woodBox(_ c: Vec, _ size: Vec) { with(.wood) { box(c, size, round: 1.0) } }
    func wall(z: Float, height: Float = 205, wide: Float = 150) { with(.wall) { box(Vec(0, height / 2, z), Vec(wide, height, 5), round: 0.8) } }
    func floorMat(from z0: Float, to z1: Float, wide: Float = 64) { with(.mat) { unsolid { box(Vec(0, 0.45, (z0 + z1) / 2), Vec(wide, 0.9, z1 - z0), round: 0.4) } } }
    /// A thin line on the floor.
    func mark(_ size: Vec) {
        thin = min(size.y, size.z) / 2; defer { thin = 0 }
        unsolid { box(Vec(), size, round: 0.1) }
    }
    func plainPad(_ c: Vec, _ size: Vec, turn: Quat = .none) { pad(c, size, turn: turn) }
    func post(_ c: Vec, _ size: Vec, turn: Quat = .none) { box(c, size, round: 1.2, turn: turn) }

    /// A stretchy band between two moving points.
    func band(_ a: @escaping (FigState) -> Vec, _ b: @escaping (FigState) -> Vec) {
        moving({ st in .span(a(st), b(st)) }) { with(.accent) { rod(Vec(0, 0, 0), Vec(1, 0, 0), 0.7, sides: 12) } }
    }
}
