import SwiftUI

// MARK: - 3D exercise figure
//
// The same poses as the side-view animations, placed in 3D: the near arm and leg on one side of the body, the far
// ones on the other, gear with plates on both ends, benches and bars as solid objects. A camera turns around the
// figure (a slow spin, or your finger), and everything is drawn far to near so it reads as one solid scene.

/// A point in the figure's space: x across the body (left/right), y up from the floor, z forward (the way the
/// figure faces in its side view).
struct P3 {
    var x: CGFloat
    var y: CGFloat
    var z: CGFloat

    static func + (a: P3, b: P3) -> P3 { P3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: P3, b: P3) -> P3 { P3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: P3, k: CGFloat) -> P3 { P3(x: a.x * k, y: a.y * k, z: a.z * k) }
    var length: CGFloat { sqrt(x * x + y * y + z * z) }
    var normalized: P3 { let l = max(0.0001, length); return self * (1 / l) }
    func dot(_ b: P3) -> CGFloat { x * b.x + y * b.y + z * b.z }
    func cross(_ b: P3) -> P3 { P3(x: y * b.z - z * b.y, y: z * b.x - x * b.z, z: x * b.y - y * b.x) }
    static func lerp(_ a: P3, _ b: P3, _ t: CGFloat) -> P3 { a + (b - a) * t }
}

/// Where the camera looks from: `yaw` 90° is the classic side view (figure facing right), 0° faces the figure.
struct Camera3D {
    var yaw: Double
    var pitch: Double = 13
    var center: CGPoint
    var scale: CGFloat
    static let target = P3(x: 0, y: 46, z: 0)

    /// Screen point and depth (bigger = nearer the viewer).
    func project(_ p: P3) -> (CGPoint, CGFloat, CGFloat) {
        let q = p - Self.target
        let a = yaw * .pi / 180, b = pitch * .pi / 180
        let x1 = q.x * CGFloat(cos(a)) + q.z * CGFloat(sin(a))
        let d1 = -q.x * CGFloat(sin(a)) + q.z * CGFloat(cos(a))
        let y2 = q.y * CGFloat(cos(b)) - d1 * CGFloat(sin(b))
        let d2 = d1 * CGFloat(cos(b)) + q.y * CGFloat(sin(b))
        let f = 520 / (520 - d2)
        return (CGPoint(x: center.x + x1 * scale * f, y: center.y - y2 * scale * f), d2, scale * f)
    }

    /// Where the eye is (520 from `target`, along the view), for telling which side of a surface it's on.
    var position: P3 {
        let a = yaw * .pi / 180, b = pitch * .pi / 180
        return Self.target + P3(x: CGFloat(-520 * cos(b) * sin(a)), y: CGFloat(520 * sin(b)), z: CGFloat(520 * cos(b) * cos(a)))
    }
}

enum Figure3D {
    // Body proportions (the same lengths as the side-view rig).
    static let shoulderHalf: CGFloat = 6.6
    static let hipHalf: CGFloat = 4.4
    /// The head: a little smaller than it was, and a little further from the shoulders on a short neck, so an arm
    /// rising from the shoulder (a press on a bench, an overhead press) passes beside the head instead of through
    /// it. It was wider than the gap between shoulder and head.
    static let headRadius: CGFloat = 6.6
    static let headLift: CGFloat = 11.8

    private enum Prim {
        case taper([P3], [CGFloat])                  // a limb: points and widths
        case ball(P3, CGFloat)
        case slab([P3], CGFloat)                     // a filled polygon with a thick rounded edge (torso, planks)
        case disc(P3, P3, CGFloat, CGFloat)          // center, axis, radius, thickness (weight plates, wheels)
        case line(P3, P3, CGFloat)
        case face([P3])                              // one face of a box
    }

    private struct Item {
        var shape: Prim
        var color: Color
        var kind: Kind = .body
        var depth: CGFloat = 0
        /// For the parts of a bench, box, incline or pad: the surface things rest on.
        var support: Support? = nil
        enum Kind { case body, head, prop, gear, muscle, cable }
    }

    /// A surface the body rests on: a bench or box (all of it below the plane of its top) or an incline or pad (a
    /// slab `half` thick either side of its plane). Anything wholly on the camera's side of that plane can't be
    /// behind the support, so the support is never drawn over it. Sorting by depth alone did that: a big bench face
    /// could sort nearer than a head or shoulders lying on one end of it, and the body seemed to sink into the
    /// bench, flickering as the view turned.
    private struct Support {
        var point: P3
        var normal: P3              // unit; up out of a box's top
        var half: CGFloat = 0
        var slab = false

        /// The side of the plane the camera is on (+1 the normal's), or nil when it's below a box's top.
        func cameraSide(_ cam: Camera3D) -> CGFloat? {
            let s = (cam.position - point).dot(normal)
            if slab { return s >= 0 ? 1 : -1 }
            return s > 0 ? 1 : nil
        }

        /// Whether a shape's middle line is on that side: it rests on the support, even where its thickness sinks
        /// into the padding a little (a back on a bench, a thigh over the bench's end). The animations keep every
        /// part's middle line out of what it rests on (MoveAnatomyTests.testNoBodyPartGoesIntoWhatItRestsOn).
        func holds(_ shape: Prim, side: CGFloat) -> Bool {
            func clear(_ p: P3) -> Bool { (p - point).dot(normal) * side - half >= -0.5 }
            switch shape {
            case .taper(let pts, _): return pts.allSatisfy(clear)
            case .ball(let c, _): return clear(c)
            case .slab(let pts, _): return pts.allSatisfy(clear)
            case .disc(let c, _, _, _): return clear(c)
            case .line(let a, let b, _): return clear(a) && clear(b)
            case .face(let pts): return pts.allSatisfy(clear)
            }
        }
    }

    // MARK: Drawing

    /// Where the slow turn swings: the middle angle and how far either side. Moves posed in profile read well from
    /// a three-quarter front view round to just past the side (30°–105°); much further round, a body on a bench
    /// ends up with the plates over its head, and a swing lingers at its ends. Moves posed facing you (lateral
    /// raises, side planks) swing around the front instead. Checked against renders of every 30°
    /// (AnimationGalleryTests.testRenderAngles) and the full-screen exercise screenshot.
    static func swingRange(_ m: Move) -> (center: Double, amplitude: Double) {
        (m.frontal || !m.front.isEmpty) ? (0, 40) : (67.5, 37.5)
    }

    /// How far the camera looks down. A body lying on a bench or the floor is seen from higher up, so its chest and
    /// head show instead of a thin sliver hidden behind the knees; standing moves keep the low, eye-level view.
    static func viewPitch(_ m: Move) -> Double {
        guard m.front.isEmpty, !m.frames.isEmpty else { return 13 }
        // How horizontal the torso is over the move: 0 standing, 1 lying flat.
        let flat = m.frames.map { pow(sin($0.lean * .pi / 180), 2) }.reduce(0, +) / Double(m.frames.count)
        return 13 + 15 * flat
    }

    static func draw(_ m: Move, time: Double, yaw: Double, ctx: GraphicsContext, size: CGSize, accent: Color,
                     muscles hl: MuscleHighlight? = nil, pitch: Double? = nil) {
        let s = min(size.width / 120, size.height / 114)
        let cam = Camera3D(yaw: yaw, pitch: pitch ?? viewPitch(m),
                           center: CGPoint(x: size.width / 2, y: size.height * 0.53), scale: s)
        var items: [Item] = []
        if !m.front.isEmpty {
            let (i, j, t) = FigureRenderer.progress(count: m.front.count, move: m, time: time)
            buildFront(FigureRenderer.lerp(m.front[i], m.front[j], t), accent: accent, hl: hl, into: &items)
        } else if !m.frames.isEmpty {
            let (i, j, t) = FigureRenderer.progress(count: m.frames.count, move: m, time: time)
            buildSide(m, FigureRenderer.lerp(m.frames[i], m.frames[j], t), accent: accent, hl: hl, into: &items)
        }
        props(m.props, benchSide: m.benchSide, into: &items)

        drawFloor(ctx, cam)
        for k in items.indices { items[k].depth = depth(items[k].shape, cam) }
        // Far to near; at the same depth, the body before what it holds.
        items.sort { $0.depth < $1.depth }
        // Near and far are measured from the torso, so arms reaching forward don't make the near leg look far.
        var center: CGFloat = 0
        for item in items where item.kind == .body {
            if case .slab = item.shape { center = item.depth; break }
        }
        for (i, item) in items.enumerated() {
            guard let support = item.support, let side = support.cameraSide(cam) else {
                render(item, cam, ctx, bodyCenter: center)
                continue
            }
            // What's resting on this support and already drawn: the support goes under it, not over it.
            let bounds = screenBounds(item.shape, cam)
            let resting = items[..<i].filter {
                $0.kind != .prop && $0.kind != .cable && support.holds($0.shape, side: side)
                    && screenBounds($0.shape, cam).intersects(bounds)
            }
            if resting.isEmpty {
                render(item, cam, ctx, bodyCenter: center)
            } else {
                ctx.drawLayer { layer in
                    render(item, cam, layer, bodyCenter: center)
                    layer.blendMode = .destinationOut
                    for r in resting { render(r, cam, layer, bodyCenter: center) }
                }
            }
        }
    }

    /// Roughly where a shape lands on screen: its points, padded by its thickness and outline.
    private static func screenBounds(_ s: Prim, _ cam: Camera3D) -> CGRect {
        let pts: [(P3, CGFloat)]
        switch s {
        case .taper(let p, let w): pts = zip(p, w).map { ($0, $1 / 2) }
        case .ball(let c, let r): pts = [(c, r)]
        case .slab(let p, let t): pts = p.map { ($0, t / 2) }
        case .disc(let c, _, let r, _): pts = [(c, r)]
        case .line(let a, let b, let w): pts = [(a, w / 2), (b, w / 2)]
        case .face(let p): pts = p.map { ($0, 0) }
        }
        var rect = CGRect.null
        for (p, r) in pts {
            let (q, _, k) = cam.project(p)
            let pad = r * k + 3
            rect = rect.union(CGRect(x: q.x - pad, y: q.y - pad, width: pad * 2, height: pad * 2))
        }
        return rect
    }

    private static func depth(_ s: Prim, _ cam: Camera3D) -> CGFloat {
        func avg(_ pts: [P3]) -> CGFloat { pts.map { cam.project($0).1 }.reduce(0, +) / CGFloat(max(1, pts.count)) }
        switch s {
        case .taper(let p, _): return avg(p)
        case .ball(let c, _): return cam.project(c).1
        case .slab(let p, _): return avg(p)
        case .disc(let c, _, _, _): return cam.project(c).1
        case .line(let a, let b, _): return avg([a, b])
        case .face(let p): return avg(p)
        }
    }

    private static func drawFloor(_ ctx: GraphicsContext, _ cam: Camera3D) {
        let grid = Color.secondary.opacity(0.16)
        for i in stride(from: -36, through: 36, by: 12) {
            let v = CGFloat(i)
            for (a, b) in [(P3(x: v, y: 0, z: -36), P3(x: v, y: 0, z: 36)), (P3(x: -36, y: 0, z: v), P3(x: 36, y: 0, z: v))] {
                var p = Path()
                p.move(to: cam.project(a).0)
                p.addLine(to: cam.project(b).0)
                ctx.stroke(p, with: .color(grid), lineWidth: 0.8)
            }
        }
        var shadow = Path()
        for k in 0...24 {
            let a = Double(k) / 24 * 2 * .pi
            let pt = cam.project(P3(x: 15 * CGFloat(cos(a)), y: 0, z: 15 * CGFloat(sin(a)))).0
            if k == 0 { shadow.move(to: pt) } else { shadow.addLine(to: pt) }
        }
        ctx.fill(shadow, with: .color(.black.opacity(0.10)))
    }

    /// The dark outline every part gets, like an inked cartoon, so overlapping limbs stay easy to tell apart.
    static let ink = Color(white: 0.06).opacity(0.92)

    private static func render(_ item: Item, _ cam: Camera3D, _ ctx: GraphicsContext, bodyCenter: CGFloat) {
        // The side of the body away from the viewer is a darker grey, so the near arm and leg stand out in front.
        var shade: CGFloat = 0
        if item.kind == .body {
            let t = min(1, max(0, (bodyCenter - item.depth) / 9))
            shade = 0.04 + 0.44 * t
        }
        // One solid, darker colour (no see-through overlay), so each part is filled in a single cheap pass.
        let fill = shade > 0 ? darker(item.color, by: shade, in: ctx.environment) : item.color
        let ow = max(1.0, cam.scale * 0.95)      // outline thickness on each side, in points
        let inked = item.kind != .muscle && item.kind != .cable
        switch item.shape {
        case .taper(let pts, let w):
            let proj = pts.map { cam.project($0) }
            let widths = zip(w, proj).map { $0 * $1.2 }
            taper(ctx, proj.map(\.0), widths, fill, outline: inked ? ow : 0,
                  gloss: item.kind == .body)
        case .ball(let c, let r):
            let (p, _, k) = cam.project(c)
            let rr = r * k
            let rect = CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)
            if inked { ctx.fill(Path(ellipseIn: rect.insetBy(dx: -ow, dy: -ow)), with: .color(ink)) }
            ctx.fill(Path(ellipseIn: rect), with: .color(fill))
            if item.kind != .muscle {
                // A soft light from the upper left.
                ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.white.opacity(0.4), .white.opacity(0)]),
                                                                      center: CGPoint(x: p.x - rr * 0.38, y: p.y - rr * 0.42),
                                                                      startRadius: 0, endRadius: rr * 0.9))
            }
        case .slab(let pts, let thick):
            let proj = pts.map { cam.project($0) }
            var path = Path()
            path.addLines(proj.map(\.0))
            path.closeSubpath()
            let k = proj.map(\.2).reduce(0, +) / CGFloat(max(1, proj.count))
            let width = thick * k
            if inked {
                ctx.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width + ow * 2, lineCap: .round, lineJoin: .round))
            }
            let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            ctx.fill(path, with: .color(fill))
            ctx.stroke(path, with: .color(fill), style: style)
        case .disc(let c, let axis, let r, let thick):
            let n = axis.normalized
            let helper = abs(n.y) < 0.9 ? P3(x: 0, y: 1, z: 0) : P3(x: 1, y: 0, z: 0)
            let u = n.cross(helper).normalized, v = n.cross(u).normalized
            func ring(_ at: P3) -> [CGPoint] {
                (0..<32).map { k in
                    let a = CGFloat(k) / 32 * 2 * .pi
                    return cam.project(at + u * (r * cos(a)) + v * (r * sin(a))).0
                }
            }
            func closed(_ pts: [CGPoint]) -> Path { var p = Path(); p.addLines(pts); p.closeSubpath(); return p }
            // The whole plate (both faces and the rim between them) is the outline around both rings; the face
            // toward the camera goes on top.
            let a = c + n * (thick / 2), b = c - n * (thick / 2)
            let (front, back) = cam.project(a).1 > cam.project(b).1 ? (a, b) : (b, a)
            let frontPts = ring(front)
            let solid = closed(convexHull(ring(back) + frontPts))
            if inked {
                ctx.stroke(solid, with: .color(ink), style: StrokeStyle(lineWidth: ow * 2, lineJoin: .round))
            }
            ctx.fill(solid, with: .color(item.color))
            ctx.fill(solid, with: .color(.black.opacity(0.32)))
            ctx.fill(closed(frontPts), with: .color(item.color))
            if inked { ctx.stroke(closed(frontPts), with: .color(ink.opacity(0.6)), lineWidth: max(0.7, ow * 0.6)) }
            let hub = cam.project(front)
            let hr = r * 0.2 * hub.2
            ctx.fill(Path(ellipseIn: CGRect(x: hub.0.x - hr, y: hub.0.y - hr, width: hr * 2, height: hr * 2)),
                     with: .color(.black.opacity(0.35)))
        case .line(let a, let b, let w):
            let pa = cam.project(a), pb = cam.project(b)
            var p = Path()
            p.move(to: pa.0)
            p.addLine(to: pb.0)
            let width = w * (pa.2 + pb.2) / 2
            if inked { ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: width + ow * 2, lineCap: .round)) }
            ctx.stroke(p, with: .color(item.color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        case .face(let pts):
            var p = Path()
            p.addLines(pts.map { cam.project($0).0 })
            p.closeSubpath()
            ctx.fill(p, with: .color(item.color))
            ctx.stroke(p, with: .color(inked ? ink : item.color.opacity(0.6)), style: StrokeStyle(lineWidth: ow * 1.4, lineJoin: .round))
        }
    }

    /// `color` with its light turned down by `amount` (0…1), as a solid colour.
    private static func darker(_ color: Color, by amount: CGFloat, in env: EnvironmentValues) -> Color {
        let r = color.resolve(in: env)
        let k = Float(max(0, 1 - amount))
        return Color(Color.Resolved(colorSpace: .sRGB, red: r.red * k, green: r.green * k, blue: r.blue * k, opacity: r.opacity))
    }

    /// The smallest convex outline around a set of points (monotone chain).
    private static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let pts = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard pts.count > 2 else { return pts }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for p in pts {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in pts.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// A limb in screen space: thick at the root, narrowing to the end, rounded joints, inked edge, a soft highlight.
    private static func taper(_ ctx: GraphicsContext, _ pts: [CGPoint], _ w: [CGFloat], _ color: Color,
                              outline ow: CGFloat, gloss: Bool) {
        guard pts.count >= 2 else { return }
        var pieces: [Path] = []
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            let vx = b.x - a.x, vy = b.y - a.y
            let len = max(0.001, hypot(vx, vy))
            let nx = -vy / len, ny = vx / len
            let ra = w[i] / 2, rb = w[i + 1] / 2
            var p = Path()
            p.move(to: CGPoint(x: a.x + nx * ra, y: a.y + ny * ra))
            p.addLine(to: CGPoint(x: b.x + nx * rb, y: b.y + ny * rb))
            p.addLine(to: CGPoint(x: b.x - nx * rb, y: b.y - ny * rb))
            p.addLine(to: CGPoint(x: a.x - nx * ra, y: a.y - ny * ra))
            p.closeSubpath()
            pieces.append(p)
        }
        for (i, q) in pts.enumerated() {
            let r = w[i] / 2
            pieces.append(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)))
        }
        if ow > 0 {
            // The outline is the same shape grown by `ow`: each piece stroked twice as wide underneath the fill.
            for piece in pieces {
                ctx.stroke(piece, with: .color(ink), style: StrokeStyle(lineWidth: ow * 2, lineCap: .round, lineJoin: .round))
            }
        }
        for piece in pieces { ctx.fill(piece, with: .color(color)) }
        if gloss {
            var hl = Path()
            let thin = w.min() ?? 3
            hl.move(to: CGPoint(x: pts[0].x - thin * 0.2, y: pts[0].y - thin * 0.24))
            for q in pts.dropFirst() { hl.addLine(to: CGPoint(x: q.x - thin * 0.2, y: q.y - thin * 0.24)) }
            ctx.stroke(hl, with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: thin * 0.28, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Side-view poses in 3D

    private static func side3(_ p: CGPoint, _ lateral: CGFloat) -> P3 { P3(x: lateral, y: 92 - p.y, z: p.x - 60) }

    private static func buildSide(_ m: Move, _ pose: Pose, accent: Color, hl: MuscleHighlight?, into items: inout [Item]) {
        let r = pose.lean * .pi / 180
        let up2 = CGVector(dx: sin(r), dy: -cos(r))
        let face2 = CGVector(dx: cos(r), dy: sin(r))
        let hip = pose.hip
        let shoulder = FigureRenderer.add(hip, up2, FigureRenderer.torso)
        let frontal = m.frontal
        // Side plank and the like are posed as seen from the front: the body lies in the picture, and its left and
        // right sides are along the line across the torso; otherwise left and right go across the scene.
        func place(_ p: CGPoint, _ lateral: CGFloat) -> P3 {
            if frontal {
                // The bottom shoulder (the far side) stays where the side view put it, on the floor arm; the rest of
                // the body is stacked above it.
                let lift = shoulderHalf - lateral
                let q = CGPoint(x: p.x - face2.dx * lift, y: p.y - face2.dy * lift)
                return P3(x: q.x - 60, y: 92 - q.y, z: 0)
            }
            return side3(p, lateral)
        }
        let forward: P3 = frontal ? P3(x: 0, y: 0, z: 1) : P3(x: 0, y: -face2.dy, z: face2.dx)
        let toward: P3 = frontal ? P3(x: 0, y: 0, z: 1) : P3(x: -1, y: 0, z: 0)   // the near side, for foreshortened forearms

        let (ne, nh) = FigureRenderer.solve(pose.na, root: shoulder, l1: FigureRenderer.upperArm,
                                            l2: FigureRenderer.foreArm * pose.nearForearm, joint: .elbow)
        let (fe, fh) = FigureRenderer.solve(pose.fa, root: shoulder, l1: FigureRenderer.upperArm,
                                            l2: FigureRenderer.foreArm * pose.farForearm, joint: .elbow)
        let (nk, nf) = FigureRenderer.solve(pose.nl, root: hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
        let (fk, ff) = FigureRenderer.solve(pose.fl, root: hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)

        let sh = shoulderHalf, hh = hipHalf
        let shN = place(shoulder, -sh), shF = place(shoulder, sh)
        let hpN = place(hip, -hh), hpF = place(hip, hh)
        let body = FigureRenderer.nearBody, torsoC = FigureRenderer.torsoColor

        // Arms: a forearm drawn shorter than it is points out of the picture; put that length back in depth.
        func hand3(_ hand: CGPoint, _ lateral: CGFloat, _ scale: CGFloat) -> P3 {
            let base = place(hand, lateral)
            guard scale < 0.98 else { return base }
            let planar = FigureRenderer.foreArm * scale
            let out = sqrt(max(0, FigureRenderer.foreArm * FigureRenderer.foreArm - planar * planar))
            return base + toward * out
        }
        let neP = place(ne, -sh - 0.6), nhP = hand3(nh, -sh - 0.6, pose.nearForearm)
        let feP = place(fe, sh + 0.6), fhP = hand3(fh, sh + 0.6, pose.farForearm)
        let nkP = place(nk, -hh), nfP = place(nf, -hh)
        let fkP = place(fk, hh), ffP = place(ff, hh)

        items.append(Item(shape: .taper([shN, neP, nhP], [7.6, 6.4, 5.4]), color: body))
        items.append(Item(shape: .taper([shF, feP, fhP], [7.6, 6.4, 5.4]), color: body))
        items.append(Item(shape: .ball(nhP, 3.4), color: body))
        items.append(Item(shape: .ball(fhP, 3.4), color: body))
        items.append(Item(shape: .taper([hpN, nkP, nfP], [10.8, 8.4, 6.4]), color: body))
        items.append(Item(shape: .taper([hpF, fkP, ffP], [10.8, 8.4, 6.4]), color: body))
        // Feet: toes where the knee points (or where the body faces with a straight leg), as in the side view.
        for (k, a, lat) in [(nk, nf, -hh), (fk, ff, hh)] {
            let toe2 = toePoint(hip: hip, knee: k, ankle: a, facing: face2)
            items.append(Item(shape: .taper([place(a, lat), place(toe2, lat)], [6.0, 5.2]), color: body))
        }
        // Torso as a solid block from the hips to the shoulders, a neck and the head.
        let chestN = place(FigureRenderer.add(hip, up2, FigureRenderer.torso * 0.72), -sh + 0.4) + forward * 0.8
        let chestF = place(FigureRenderer.add(hip, up2, FigureRenderer.torso * 0.72), sh - 0.4) + forward * 0.8
        items.append(Item(shape: .slab([shN, shF, chestF, hpF, hpN, chestN], 9.4), color: torsoC))
        let neckBase = place(FigureRenderer.add(shoulder, up2, 1.5), 0)
        // Lying face up (a bench, the floor): the head rests on what the back rests on. The torso's back is 4.7 below
        // its middle line, so a head level with that line sank its bottom into the bench (or the floor).
        let rest = P3(x: 0, y: max(0, forward.y) * max(0, headRadius - 4.0 - 0.6), z: 0)
        let headC = place(FigureRenderer.add(shoulder, up2, headLift), 0) + forward * 0.6 + rest
        let neckTop = place(FigureRenderer.add(shoulder, up2, headLift - headRadius + 1.6), 0) + rest
        items.append(Item(shape: .taper([neckBase, neckTop], [5.6, 5.6]), color: torsoC))
        items.append(Item(shape: .ball(headC, headRadius), color: body, kind: .head))

        if let hl {
            muscles(hl, shoulders: (shN, shF), elbows: (neP, feP), hands: (nhP, fhP), hips: (hpN, hpF), knees: (nkP, fkP),
                    forward: forward, into: &items)
        }

        // Gear
        let mid = P3.lerp(nhP, fhP, 0.5)
        let across = frontal ? (shF - shN).normalized : P3(x: 1, y: 0, z: 0)
        switch pose.gear {
        case .barbell:
            barbell(center: frontal ? mid : P3(x: 0, y: mid.y, z: mid.z), across: across, accent: accent, into: &items)
        case .backBar:
            let c2 = FigureRenderer.add(FigureRenderer.add(shoulder, up2, 0.5), CGVector(dx: -cos(r), dy: -sin(r)), 4.5)
            barbell(center: side3(c2, 0), across: across, accent: accent, into: &items)
        case .hipBar:
            barbell(center: side3(CGPoint(x: hip.x + 1, y: hip.y - 6), 0), across: across, accent: accent, into: &items)
        case .dumbbells:
            dumbbell(at: nhP, across: across, accent: accent, into: &items)
            dumbbell(at: fhP, across: across, accent: accent, into: &items)
        case .dumbbell:
            dumbbell(at: nhP, across: across, accent: accent, into: &items)
        case .kettle:
            items.append(Item(shape: .ball(P3(x: 0, y: mid.y - 3.5, z: mid.z), 5), color: accent, kind: .gear))
            items.append(Item(shape: .line(nhP, fhP, 1.6), color: FigureRenderer.propColor, kind: .gear))
        case .wheel:
            let w = P3(x: 0, y: 5.5, z: mid.z)
            items.append(Item(shape: .disc(w, across, 5.5, 2.4), color: accent, kind: .gear))
            items.append(Item(shape: .line(w - across * 6, w + across * 6, 1.4), color: FigureRenderer.propColor, kind: .gear))
        case .handle:
            for h in [nhP, fhP] {
                items.append(Item(shape: .line(h - across * 3, h + across * 3, 2.2), color: accent, kind: .gear))
            }
        case .band, .none:
            break
        }

        // Cables and the landmine
        if let anchor = m.cable {
            cableTower(anchor: anchor, to: mid, into: &items)
        }
        if let pivot = m.landmine {
            let p = side3(pivot, 0)
            let dir = mid - p
            let end = mid + dir * 0.12
            items.append(Item(shape: .line(p, end, 2.2), color: Color(white: 0.6), kind: .gear))
            items.append(Item(shape: .disc(p + dir * 0.78, dir, 6.5, 2.4), color: accent, kind: .gear))
        }
    }

    /// The toe of a foot in the side-view plane (the same rule as the 2D figure: toes go where the knee points).
    private static func toePoint(hip: CGPoint, knee: CGPoint, ankle: CGPoint, facing: CGVector) -> CGPoint {
        let sx = ankle.x - knee.x, sy = ankle.y - knee.y
        let sl = max(0.001, hypot(sx, sy))
        let ux = sx / sl, uy = sy / sl
        let lx = ankle.x - hip.x, ly = ankle.y - hip.y
        let ll = max(0.001, hypot(lx, ly))
        let t = ((knee.x - hip.x) * lx + (knee.y - hip.y) * ly) / (ll * ll)
        let kx = knee.x - (hip.x + lx * t), ky = knee.y - (hip.y + ly * t)
        let hint = hypot(kx, ky) > 1.5 ? CGVector(dx: kx, dy: ky) : facing
        let along = hint.dx * ux + hint.dy * uy
        var tx = hint.dx - along * ux, ty = hint.dy - along * uy
        let tl = hypot(tx, ty)
        if tl < 0.2 { tx = -uy; ty = ux } else { tx /= tl; ty /= tl }
        if abs(uy) > 0.7 && ankle.y > 82 {
            let dy = min(1, max(-0.2, (91.2 - ankle.y) / 5.6))
            let dx = (tx >= 0 ? 1 : -1) * sqrt(max(0, 1 - dy * dy))
            return CGPoint(x: ankle.x + dx * 5.6, y: ankle.y + dy * 5.6)
        }
        return CGPoint(x: ankle.x + tx * 5.6 + ux * 1.6, y: ankle.y + ty * 5.6 + uy * 1.6)
    }

    // MARK: Front-view poses in 3D

    private static func buildFront(_ p: FrontPose, accent: Color, hl: MuscleHighlight?, into items: inout [Item]) {
        let r = p.side * .pi / 180
        let up = P3(x: CGFloat(sin(r)), y: CGFloat(cos(r)), z: 0)
        let sideV = P3(x: CGFloat(cos(r)), y: -CGFloat(sin(r)), z: 0)
        let hipC = P3(x: 0, y: 38, z: 0)
        let top = hipC + up * FigureRenderer.torso
        let body = FigureRenderer.nearBody, torsoC = FigureRenderer.torsoColor
        let forward = P3(x: 0, y: 0, z: 1)
        let ls = top - sideV * 7.2, rs = top + sideV * 7.2
        let lh = hipC - sideV * hipHalf, rh = hipC + sideV * hipHalf

        // Legs and feet
        for (hp, knee, ankle) in [(lh, P3(x: -6, y: 19, z: 0.5), P3(x: -7, y: 2, z: 0)), (rh, P3(x: 6, y: 19, z: 0.5), P3(x: 7, y: 2, z: 0))] {
            items.append(Item(shape: .taper([hp, knee, ankle], [10.8, 8.4, 6.4]), color: body))
            let toe = ankle + P3(x: ankle.x > 0 ? 1.2 : -1.2, y: 0, z: 5.6)
            items.append(Item(shape: .taper([ankle + P3(x: 0, y: 0, z: -1), toe], [6.0, 5.2]), color: body))
        }
        // Torso, neck, head
        let lc = top - sideV * 6.4 - up * 7, rc = top + sideV * 6.4 - up * 7
        items.append(Item(shape: .slab([top - sideV * 5.6, top + sideV * 5.6, rc, rh, lh, lc], 9.4), color: torsoC))
        items.append(Item(shape: .taper([top + up * 1.5, top + up * (headLift - headRadius + 1.6)], [5.6, 5.6]), color: torsoC))
        items.append(Item(shape: .ball(top + up * headLift + forward * 0.6, headRadius), color: body, kind: .head))

        // Arms (pointing toward the viewer as much as `forward` says)
        func arm(_ root: P3, _ sign: CGFloat, moving: Bool) -> (P3, P3) {
            let a = (moving ? p.abduct : 4) * .pi / 180
            let b = (moving ? p.abduct + p.elbow : 6) * .pi / 180
            let f = CGFloat(moving ? p.forward : 0)
            func dir(_ ang: Double) -> P3 {
                let flat = sideV * (sign * CGFloat(sin(ang))) - up * CGFloat(cos(ang))
                return (flat * (1 - f) + forward * f).normalized
            }
            let elbow = root + dir(a) * FigureRenderer.upperArm
            let hand = elbow + dir(b) * FigureRenderer.foreArm
            items.append(Item(shape: .taper([root, elbow, hand], [7.6, 6.4, 5.4]), color: body))
            items.append(Item(shape: .ball(hand, 3.4), color: body))
            return (elbow, hand)
        }
        let (le, lhand) = arm(ls, -1, moving: !p.oneArm)
        let (re, rhand) = arm(rs, 1, moving: true)

        if let hl {
            muscles(hl, shoulders: (ls, rs), elbows: (le, re), hands: (lhand, rhand), hips: (lh, rh),
                    knees: (P3(x: -6, y: 19, z: 0.5), P3(x: 6, y: 19, z: 0.5)), forward: forward, into: &items)
        }

        let across = P3(x: 1, y: 0, z: 0)
        switch p.gear {
        case .dumbbells:
            dumbbell(at: lhand, across: P3(x: 0, y: 0, z: 1), accent: accent, into: &items)
            dumbbell(at: rhand, across: P3(x: 0, y: 0, z: 1), accent: accent, into: &items)
        case .dumbbell:
            dumbbell(at: rhand, across: P3(x: 0, y: 0, z: 1), accent: accent, into: &items)
        case .handle:
            items.append(Item(shape: .line(rhand - P3(x: 0, y: 0, z: 3), rhand + P3(x: 0, y: 0, z: 3), 2.2), color: accent, kind: .gear))
            if !p.oneArm {
                items.append(Item(shape: .line(lhand - P3(x: 0, y: 0, z: 3), lhand + P3(x: 0, y: 0, z: 3), 2.2), color: accent, kind: .gear))
            } else {
                // A one-arm cable raise: the cable runs across the body from a low pulley on the other side.
                let anchor = P3(x: -40, y: 6, z: 0)
                tower(at: P3(x: -46, y: 0, z: 0), into: &items)
                items.append(Item(shape: .line(anchor, rhand, 0.7), color: Color(white: 0.3), kind: .cable))
            }
        case .barbell:
            barbell(center: P3.lerp(lhand, rhand, 0.5), across: across, accent: accent, into: &items)
        case .band:
            let sag = P3.lerp(lhand, rhand, 0.5) + P3(x: 0, y: -2.5, z: 0)
            items.append(Item(shape: .taper([lhand, sag, rhand], [2.2, 2.2, 2.2]), color: accent, kind: .gear))
        default:
            break
        }
    }

    // MARK: Muscles, gear and props

    private static func muscles(_ hl: MuscleHighlight, shoulders: (P3, P3), elbows: (P3, P3), hands: (P3, P3),
                                hips: (P3, P3), knees: (P3, P3), forward f: P3, into items: inout [Item]) {
        func band(_ a: P3, _ b: P3, _ t0: CGFloat, _ t1: CGFloat, _ off: P3, _ w: CGFloat, _ m: Muscle) {
            guard let c = hl.tint(m) else { return }
            items.append(Item(shape: .taper([P3.lerp(a, b, t0) + off, P3.lerp(a, b, t1) + off], [w, w * 0.85]), color: c, kind: .muscle))
        }
        let shoulderMid = P3.lerp(shoulders.0, shoulders.1, 0.5), hipMid = P3.lerp(hips.0, hips.1, 0.5)
        for side in [0, 1] {
            let sh = side == 0 ? shoulders.0 : shoulders.1
            let el = side == 0 ? elbows.0 : elbows.1
            let hd = side == 0 ? hands.0 : hands.1
            let hp = side == 0 ? hips.0 : hips.1
            let kn = side == 0 ? knees.0 : knees.1
            band(sh, el, 0.25, 0.85, f * 1.9, 3.0, .biceps)
            band(sh, el, 0.22, 0.85, f * -1.9, 3.0, .triceps)
            band(el, hd, 0.12, 0.7, P3(x: 0, y: 0, z: 0), 3.0, .forearms)
            band(hp, kn, 0.18, 0.86, f * 2.4, 4.0, .quads)
            band(hp, kn, 0.2, 0.86, f * -2.4, 4.0, .hamstrings)
            if let c = hl.tint(.shoulders) { items.append(Item(shape: .ball(P3.lerp(sh, el, 0.14), 3.4), color: c, kind: .muscle)) }
            if let c = hl.tint(.glutes) { items.append(Item(shape: .ball(hp + f * -3.2 + P3(x: 0, y: 1, z: 0), 3.6), color: c, kind: .muscle)) }
            // The chest and back on each side of the torso, front and back.
            let chestTop = P3.lerp(sh, shoulderMid, 0.35)
            let chestBottom = P3.lerp(chestTop, hp, 0.45)
            if let c = hl.tint(.chest) {
                items.append(Item(shape: .ball(P3.lerp(chestTop, chestBottom, 0.45) + f * 3.6, 3.6), color: c, kind: .muscle))
            }
            if let c = hl.tint(.back) { items.append(Item(shape: .taper([chestTop + f * -4.4, P3.lerp(chestTop, hp, 0.65) + f * -4.4], [5.4, 3.8]), color: c, kind: .muscle)) }
        }
        if let c = hl.tint(.core) {
            items.append(Item(shape: .taper([P3.lerp(shoulderMid, hipMid, 0.45) + f * 4.2, P3.lerp(shoulderMid, hipMid, 0.92) + f * 4.2], [5.6, 5.0]),
                              color: c, kind: .muscle))
        }
    }

    private static func barbell(center c: P3, across: P3, accent: Color, into items: inout [Item]) {
        let a = across.normalized
        items.append(Item(shape: .line(c - a * 22, c + a * 22, 1.6), color: Color(white: 0.62), kind: .gear))
        for s in [CGFloat(-1), 1] {
            items.append(Item(shape: .disc(c + a * (16 * s), a, 8.5, 2.6), color: accent, kind: .gear))
            items.append(Item(shape: .disc(c + a * (13.8 * s), a, 2.0, 1.0), color: Color(white: 0.55), kind: .gear))
        }
    }

    private static func dumbbell(at h: P3, across: P3, accent: Color, into items: inout [Item]) {
        let a = across.normalized
        items.append(Item(shape: .line(h - a * 4, h + a * 4, 1.4), color: Color(white: 0.6), kind: .gear))
        for s in [CGFloat(-1), 1] {
            items.append(Item(shape: .disc(h + a * (3.4 * s), a, 3.6, 1.8), color: accent, kind: .gear))
        }
    }

    private static func cableTower(anchor: CGPoint, to hand: P3, into items: inout [Item]) {
        let right = anchor.x > 60
        let post = right ? min(anchor.x + 5, 116) : max(anchor.x - 5, 4)
        // The stack stands a little off to the side, so from the front it doesn't hide the body; the cable still
        // runs from its pulley to the hands.
        tower(at: P3(x: 14, y: 0, z: post - 60), into: &items)
        let a = side3(anchor, 14)
        items.append(Item(shape: .ball(a, 2.4), color: FigureRenderer.propColor, kind: .prop))
        items.append(Item(shape: .line(a, hand, 0.7), color: Color(white: 0.3), kind: .cable))
    }

    private static func tower(at base: P3, into items: inout [Item]) {
        let metal = FigureRenderer.propColor
        items.append(Item(shape: .line(base, base + P3(x: 0, y: 102, z: 0), 2.6), color: metal, kind: .prop))
        box(center: base + P3(x: 0, y: 16, z: 0), size: P3(x: 6, y: 24, z: 5), color: metal, into: &items)
        items.append(Item(shape: .line(base + P3(x: -7, y: 0, z: 0), base + P3(x: 7, y: 0, z: 0), 2.6), color: metal, kind: .prop))
    }

    private static func box(center c: P3, size s: P3, color: Color, support: Support? = nil, into items: inout [Item]) {
        let hx = s.x / 2, hy = s.y / 2, hz = s.z / 2
        func v(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> P3 { c + P3(x: x * hx, y: y * hy, z: z * hz) }
        let faces: [[P3]] = [
            [v(-1, 1, -1), v(1, 1, -1), v(1, 1, 1), v(-1, 1, 1)],     // top
            [v(-1, -1, 1), v(1, -1, 1), v(1, 1, 1), v(-1, 1, 1)],     // front
            [v(-1, -1, -1), v(1, -1, -1), v(1, 1, -1), v(-1, 1, -1)], // back
            [v(1, -1, -1), v(1, -1, 1), v(1, 1, 1), v(1, 1, -1)],     // right
            [v(-1, -1, -1), v(-1, -1, 1), v(-1, 1, 1), v(-1, 1, -1)], // left
        ]
        for (i, f) in faces.enumerated() {
            // The top catches the light a little.
            items.append(Item(shape: .face(f), color: i == 0 ? color.opacity(0.85) : color, kind: .prop, support: support))
        }
    }

    private static func props(_ props: [Prop], benchSide: CGFloat = 0, into items: inout [Item]) {
        let metal = FigureRenderer.propColor
        for prop in props {
            switch prop {
            case .bench(let x0, let x1, let y):
                let top = 92 - y
                let seat = Support(point: P3(x: 0, y: top, z: 0), normal: P3(x: 0, y: 1, z: 0))
                let bx = benchSide
                box(center: P3(x: bx, y: top - 1.8, z: (x0 + x1) / 2 - 60), size: P3(x: 13, y: 3.6, z: x1 - x0), color: metal,
                    support: seat, into: &items)
                for (lx, lz) in [(CGFloat(-5), x0 + 3), (5, x0 + 3), (-5, x1 - 3), (5, x1 - 3)] {
                    items.append(Item(shape: .line(P3(x: bx + lx, y: top - 3.6, z: lz - 60), P3(x: bx + lx, y: 0, z: lz - 60), 1.6),
                                      color: metal, kind: .prop, support: seat))
                }
            case .incline(let a, let b), .pad(let a, let b):
                let w: CGFloat
                if case .pad = prop { w = 4.5 } else { w = 6.5 }
                let pa = side3(a, 0), pb = side3(b, 0)
                let surface = Support(point: P3.lerp(pa, pb, 0.5), normal: (pb - pa).cross(P3(x: 1, y: 0, z: 0)).normalized,
                                      half: 1.7, slab: true)
                items.append(Item(shape: .slab([pa + P3(x: -w, y: 0, z: 0), pb + P3(x: -w, y: 0, z: 0),
                                                pb + P3(x: w, y: 0, z: 0), pa + P3(x: w, y: 0, z: 0)], 3.4), color: metal, kind: .prop,
                                  support: surface))
                if case .incline = prop {
                    let m = P3.lerp(pa, pb, 0.5)
                    items.append(Item(shape: .line(m, P3(x: 0, y: 0, z: m.z), 1.8), color: metal, kind: .prop))
                }
            case .pullBar(let p):
                let c = side3(p, 0)
                items.append(Item(shape: .line(c + P3(x: -20, y: 0, z: 0), c + P3(x: 20, y: 0, z: 0), 1.8), color: Color(white: 0.6), kind: .prop))
                for s in [CGFloat(-20), 20] {
                    items.append(Item(shape: .line(c + P3(x: s, y: 0, z: 0), P3(x: s, y: 0, z: c.z), 2), color: metal.opacity(0.8), kind: .prop))
                }
            case .dipBar(let p):
                let c = side3(p, 0)
                for s in [CGFloat(-9.5), 9.5] {
                    items.append(Item(shape: .line(c + P3(x: s, y: 0, z: -18), c + P3(x: s, y: 0, z: 18), 2.2), color: metal, kind: .prop))
                    for e in [CGFloat(-14), 14] {
                        items.append(Item(shape: .line(c + P3(x: s, y: 0, z: e), P3(x: s, y: 0, z: c.z + e), 2), color: metal, kind: .prop))
                    }
                }
            case .box(let rect):
                box(center: P3(x: 0, y: 92 - rect.midY, z: rect.midX - 60), size: P3(x: 18, y: rect.height, z: rect.width),
                    color: metal.opacity(0.9),
                    support: Support(point: P3(x: 0, y: 92 - rect.minY, z: 0), normal: P3(x: 0, y: 1, z: 0)), into: &items)
            case .wall(let x):
                let z = x - 60
                // A see-through panel, so the body still shows when the camera is on the wall's far side.
                items.append(Item(shape: .face([P3(x: -17, y: 0, z: z), P3(x: 17, y: 0, z: z), P3(x: 17, y: 100, z: z), P3(x: -17, y: 100, z: z)]),
                                  color: Color.gray.opacity(0.2), kind: .cable))
            }
        }
    }
}

