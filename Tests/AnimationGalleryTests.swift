import SwiftUI
import XCTest
@testable import GymLog

/// Draws every built-in exercise animation at each of its key poses onto contact sheets and prints them into the
/// test log (as base64 JPEG between GALLERY markers), so the animations can be reviewed by eye without a phone.
@MainActor
final class AnimationGalleryTests: XCTestCase {

    private var allNames: [String] {
        var names = Set<String>()
        for d in ProgramStore.defaultDays { d.exercises.forEach { names.insert($0.name) } }
        for p in PlanLibrary.all { p.days.forEach { $0.exercises.forEach { names.insert($0.name) } } }
        for list in ProgramStore.suggestedSwaps.values { list.forEach { names.insert($0) } }
        TravelCatalog.all.forEach { names.insert($0.name) }
        for t in Calisthenics.tracks { t.steps.forEach { names.insert($0.name) } }
        LibraryProbe.names.forEach { names.insert($0) }
        return names.sorted()
    }

    /// The moment in the loop when a move shows key pose `k` exactly.
    private func time(_ m: Move, pose k: Int, of n: Int) -> Double {
        guard n > 1 else { return 0 }
        if m.cycle { return m.seconds * Double(k) / Double(n) }
        let p = Double(k) / Double(n - 1)
        let shaped = p * 0.84 + 0.08
        let phase = m.slowDown ? 0.3 * shaped : shaped / 2
        return m.seconds * phase
    }

    private struct Entry { let names: [String]; let move: Move }

    private var entries: [Entry] {
        var out: [Entry] = []
        var seen: [String: Int] = [:]
        for name in allNames {
            guard let m = ExerciseMoves.builtIn(named: name) else { continue }
            let key = "\(m.frames)|\(m.front)|\(m.props)|\(String(describing: m.cable))|\(String(describing: m.landmine))"
            if let i = seen[key] {
                out[i] = Entry(names: out[i].names + [name], move: out[i].move)
            } else {
                seen[key] = out.count
                out.append(Entry(names: [name], move: m))
            }
        }
        return out
    }

    private struct Sheet: View {
        let rows: [(String, Move, [(Double, Double)])]

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .center, spacing: 4) {
                        Text(row.0)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(width: 150, alignment: .leading)
                            .lineLimit(4)
                        ForEach(Array(row.2.enumerated()), id: \.offset) { _, shot in
                            Canvas { ctx, size in
                                Figure3D.draw(row.1, time: shot.0, yaw: shot.1, ctx: ctx, size: size, accent: .blue,
                                              muscles: MuscleHighlight([.chest, .triceps]))
                            }
                            .frame(width: 120, height: 114)
                            .background(Color(white: 0.97))
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        }
    }

    private struct AngleSheet: View {
        /// Label, move, the moment to show, and a camera pitch (nil = the figure's own).
        let rows: [(String, Move, Double, Double?)]
        let yaws: [Double]
        /// Each figure's size (bigger for close-ups).
        var cell = CGSize(width: 110, height: 104)

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("yaw →").font(.system(size: 10, weight: .semibold)).frame(width: 130, alignment: .leading)
                    ForEach(yaws, id: \.self) { y in
                        Text("\(Int(y))°").font(.system(size: 10, weight: .semibold)).frame(width: cell.width)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 4) {
                        Text(row.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.black)
                            .frame(width: 130, alignment: .leading).lineLimit(3)
                        ForEach(yaws, id: \.self) { y in
                            Canvas { ctx, size in
                                Figure3D.draw(row.1, time: row.2, yaw: y, ctx: ctx, size: size, accent: .blue,
                                              muscles: MuscleHighlight([.chest, .triceps]), pitch: row.3)
                            }
                            .frame(width: cell.width, height: cell.height)
                            .background(Color(white: 0.97))
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        }
    }

    /// The figures the slow turn shows, all the way round: each move with its own camera, and the bench press with
    /// the old low camera for comparison. Pages 90+.
    func testRenderAngles() throws {
        let picks: [(String, String)] = [("Bench press", "bench"), ("Squat", "squat"), ("Plank", "plank"),
                                         ("Side plank", "sideplank"), ("Lateral raise", "lateral"), ("Bent-over row", "row"),
                                         ("Dips", "dips"), ("Romanian deadlift", "rdl")]
        var rows: [(String, Move, Double, Double?)] = []
        for (label, id) in picks {
            guard let m = ExerciseMoves.byID(id) else { continue }
            let n = m.front.isEmpty ? m.frames.count : m.front.count
            let mid = time(m, pose: min(n - 1, n / 2), of: n)
            let r = Figure3D.swingRange(m)
            rows.append(("\(label) · pitch \(Int(Figure3D.viewPitch(m)))° · swings \(Int(r.center - r.amplitude))°–\(Int(r.center + r.amplitude))°",
                         m, mid, nil))
            if id == "bench" { rows.append(("Bench press · old 13°", m, mid, 13)) }
        }
        let yaws: [Double] = stride(from: 0, to: 360, by: 30).map(Double.init)
        let renderer = ImageRenderer(content: AngleSheet(rows: rows, yaws: yaws))
        renderer.scale = 1.4
        guard let image = renderer.uiImage, let data = image.jpegData(compressionQuality: 0.72) else {
            return XCTFail("Couldn't render the angles page")
        }
        let b64 = data.base64EncodedString()
        print("GALLERY p90 BEGIN \(data.count)")
        for _ in 0..<2 {
            var i = b64.startIndex, n = 0
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p90 c\(n) \(b64[i..<j])")
                i = j
                n += 1
            }
        }
        print("GALLERY p90 END")
    }

    /// Every move done on something (a bench, box, incline or pad) at its first and middle poses, from all the way
    /// round, to check the body never sinks into what it lies, sits or stands on. Pages 91+.
    func testRenderSupportAngles() throws {
        let supported = entries.filter { e in
            e.move.props.contains { p in
                switch p {
                case .bench, .box, .incline, .pad: return true
                default: return false
                }
            }
        }
        var rows: [(String, Move, Double, Double?)] = []
        for e in supported {
            let n = e.move.front.isEmpty ? e.move.frames.count : e.move.front.count
            let name = e.names.first ?? "?"
            rows.append(("\(name) · start", e.move, time(e.move, pose: 0, of: n), nil))
            rows.append(("\(name) · middle", e.move, time(e.move, pose: min(n - 1, n / 2), of: n), nil))
        }
        let yaws: [Double] = stride(from: 0, to: 360, by: 30).map(Double.init)
        var page = 91
        for start in stride(from: 0, to: rows.count, by: 12) {
            let slice = Array(rows[start..<min(rows.count, start + 12)])
            let renderer = ImageRenderer(content: AngleSheet(rows: slice, yaws: yaws))
            renderer.scale = 1.4
            if let image = renderer.uiImage, let data = image.jpegData(compressionQuality: 0.72) {
                emit(page: page, data)
            } else {
                XCTFail("Couldn't render page \(page)")
            }
            page += 1
        }
        XCTAssertGreaterThan(supported.count, 10)
    }

    /// Close-ups of moves lying on a bench, through the angles the slow turn shows and through the rep, big enough to
    /// see where the head and back meet the bench. Page 97.
    func testRenderBenchCloseUps() throws {
        var rows: [(String, Move, Double, Double?)] = []
        for (label, id) in [("Bench press", "bench"), ("Incline DB press", "incdb")] {
            guard let m = ExerciseMoves.byID(id) else { continue }
            let n = m.frames.count
            for k in Set([0, n / 3, n / 2, (2 * n) / 3]).sorted() where k < n {
                rows.append(("\(label) · pose \(k + 1) of \(n)", m, time(m, pose: k, of: n), nil))
            }
        }
        let yaws: [Double] = [30, 45, 60, 75, 90, 105, 135]
        let renderer = ImageRenderer(content: AngleSheet(rows: rows, yaws: yaws, cell: CGSize(width: 260, height: 240)))
        renderer.scale = 1.6
        guard let image = renderer.uiImage, let data = image.jpegData(compressionQuality: 0.8) else {
            return XCTFail("Couldn't render the close-ups")
        }
        emit(page: 97, data)
    }

    /// The joints of every move done on a bench, box, incline or pad, at each key pose and halfway between them, as
    /// GEOM lines (side-view points), for measuring whether any part of the body goes into what it rests on.
    func testDumpSupportGeometry() {
        var dumped = 0
        for e in entries {
            let m = e.move
            let supported = m.props.contains { p in
                switch p {
                case .bench, .box, .incline, .pad: return true
                default: return false
                }
            }
            guard supported, !m.frames.isEmpty else { continue }
            var props: [String] = []
            for p in m.props {
                switch p {
                case .bench(let x0, let x1, let y): props.append("[\"bench\",\(x0),\(x1),\(y)]")
                case .box(let r): props.append("[\"box\",\(r.minX),\(r.minY),\(r.maxX),\(r.maxY)]")
                case .incline(let a, let b): props.append("[\"incline\",\(a.x),\(a.y),\(b.x),\(b.y)]")
                case .pad(let a, let b): props.append("[\"pad\",\(a.x),\(a.y),\(b.x),\(b.y)]")
                default: break
                }
            }
            func q(_ c: CGPoint) -> String { String(format: "[%.2f,%.2f]", c.x, c.y) }
            var poses: [String] = []
            let n = m.frames.count
            for i in 0..<n {
                var at: [(String, Pose)] = [("frame \(i + 1)", m.frames[i])]
                if i + 1 < n { at.append(("frames \(i + 1)-\(i + 2)", FigureRenderer.lerp(m.frames[i], m.frames[i + 1], 0.5))) }
                for (label, p) in at {
                    let r = p.lean * .pi / 180
                    let up = CGVector(dx: sin(r), dy: -cos(r))
                    let sh = FigureRenderer.add(p.hip, up, FigureRenderer.torso)
                    let (ne, nh) = FigureRenderer.solve(p.na, root: sh, l1: FigureRenderer.upperArm,
                                                        l2: FigureRenderer.foreArm * p.nearForearm, joint: .elbow)
                    let (fe, fh) = FigureRenderer.solve(p.fa, root: sh, l1: FigureRenderer.upperArm,
                                                        l2: FigureRenderer.foreArm * p.farForearm, joint: .elbow)
                    let (nk, nf) = FigureRenderer.solve(p.nl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
                    let (fk, ff) = FigureRenderer.solve(p.fl, root: p.hip, l1: FigureRenderer.thigh, l2: FigureRenderer.shin, joint: .knee)
                    poses.append("{\"label\":\"\(label)\",\"lean\":\(p.lean),\"hip\":\(q(p.hip)),\"sh\":\(q(sh)),"
                                 + "\"ne\":\(q(ne)),\"nh\":\(q(nh)),\"fe\":\(q(fe)),\"fh\":\(q(fh)),"
                                 + "\"nk\":\(q(nk)),\"nf\":\(q(nf)),\"fk\":\(q(fk)),\"ff\":\(q(ff))}")
                }
            }
            let name = e.names.joined(separator: " / ").replacingOccurrences(of: "\"", with: "'")
            print("GEOM {\"name\":\"\(name)\",\"props\":[\(props.joined(separator: ","))],\"poses\":[\(poses.joined(separator: ","))]}")
            dumped += 1
        }
        XCTAssertGreaterThan(dumped, 10)
    }

    /// Every built-in move exactly as written (key poses with their reach points and fixed angles, timing, equipment),
    /// as GEOMSPEC JSON lines, for checking all of them through the whole rep: how the in-between poses move, any
    /// sudden jumps, and the loop back to the start.
    func testDumpMoveSpecs() throws {
        func d(_ x: CGFloat) -> Double { (Double(x) * 1000).rounded() / 1000 }
        func limb(_ l: LimbSpec) -> [String: Any] {
            switch l {
            case .ik(let p, let h): return ["ik": [d(p.x), d(p.y), d(h.dx), d(h.dy)]]
            case .fk(let a, let b): return ["fk": [a, b]]
            }
        }
        var dumped = 0
        for e in entries {
            let m = e.move
            var props: [[Any]] = []
            for p in m.props {
                switch p {
                case .bench(let x0, let x1, let y): props.append(["bench", d(x0), d(x1), d(y)])
                case .incline(let a, let b): props.append(["incline", d(a.x), d(a.y), d(b.x), d(b.y)])
                case .pad(let a, let b): props.append(["pad", d(a.x), d(a.y), d(b.x), d(b.y)])
                case .pullBar(let c): props.append(["pullBar", d(c.x), d(c.y)])
                case .dipBar(let c): props.append(["dipBar", d(c.x), d(c.y)])
                case .box(let r): props.append(["box", d(r.minX), d(r.minY), d(r.maxX), d(r.maxY)])
                case .wall(let x): props.append(["wall", d(x)])
                }
            }
            let frames: [[String: Any]] = m.frames.map { p in
                ["hip": [d(p.hip.x), d(p.hip.y)], "lean": p.lean, "na": limb(p.na), "fa": limb(p.fa), "nl": limb(p.nl),
                 "fl": limb(p.fl), "gear": "\(p.gear)", "nfa": d(p.nearForearm), "ffa": d(p.farForearm)]
            }
            let front: [[String: Any]] = m.front.map { f in
                ["abduct": f.abduct, "elbow": f.elbow, "side": f.side, "gear": "\(f.gear)", "oneArm": f.oneArm, "forward": f.forward]
            }
            var spec: [String: Any] = ["names": e.names, "seconds": m.seconds, "cycle": m.cycle, "slowDown": m.slowDown,
                                       "frontal": m.frontal, "benchSide": d(m.benchSide), "props": props,
                                       "frames": frames, "front": front]
            if let c = m.cable { spec["cable"] = [d(c.x), d(c.y)] }
            if let l = m.landmine { spec["landmine"] = [d(l.x), d(l.y)] }
            let data = try JSONSerialization.data(withJSONObject: spec, options: [.sortedKeys])
            print("GEOMSPEC " + String(decoding: data, as: UTF8.self))
            dumped += 1
        }
        XCTAssertGreaterThan(dumped, 40)
    }

    /// Prints a page as numbered base64 pieces between GALLERY markers, twice (a piece swallowed by other log lines
    /// is filled in by the second copy).
    private func emit(page: Int, _ data: Data) {
        let b64 = data.base64EncodedString()
        print("GALLERY p\(page) BEGIN \(data.count)")
        for _ in 0..<2 {
            var i = b64.startIndex, n = 0
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p\(page) c\(n) \(b64[i..<j])")
                i = j
                n += 1
            }
        }
        print("GALLERY p\(page) END")
    }

    func testRenderGallery() throws {
        let all = entries
        print("GALLERY count \(all.count) moves for \(allNames.count) names")
        let perPage = 14
        var page = 0
        for start in stride(from: 0, to: all.count, by: perPage) {
            let slice = all[start..<min(all.count, start + perPage)]
            // Each key pose at the three-quarter angle the thumbnails use, then the middle pose from the front and
            // from behind, to check the figure holds together all the way round.
            let rows: [(String, Move, [(Double, Double)])] = slice.map { e in
                let n = e.move.front.isEmpty ? e.move.frames.count : e.move.front.count
                let poses = min(n, 3)
                var shots = (0..<poses).map { k in (time(e.move, pose: k * (n - 1) / max(1, poses - 1), of: n), 58.0) }
                let mid = time(e.move, pose: min(n - 1, n / 2), of: n)
                shots.append((mid, 0))
                shots.append((mid, 150))
                return (e.names.joined(separator: " / "), e.move, shots)
            }
            let renderer = ImageRenderer(content: Sheet(rows: rows))
            renderer.scale = 1.5
            guard let image = renderer.uiImage, let data = image.jpegData(compressionQuality: 0.72) else {
                XCTFail("Couldn't render page \(page)")
                continue
            }
            let b64 = data.base64EncodedString()
            print("GALLERY p\(page) BEGIN \(data.count)")
            // Each piece is numbered and the whole page printed twice: other log lines can land in the middle of
            // the test output and swallow a piece, and the second copy fills it in.
            for _ in 0..<2 {
                var i = b64.startIndex, n = 0
                while i < b64.endIndex {
                    let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                    print("GALLERY p\(page) c\(n) \(b64[i..<j])")
                    i = j
                    n += 1
                }
            }
            print("GALLERY p\(page) END")
            page += 1
        }
        XCTAssertGreaterThan(page, 0)
    }
}
