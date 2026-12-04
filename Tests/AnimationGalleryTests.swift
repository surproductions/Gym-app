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
        let rows: [(String, Move, [Double])]

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .center, spacing: 4) {
                        Text(row.0)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(width: 150, alignment: .leading)
                            .lineLimit(4)
                        ForEach(Array(row.2.enumerated()), id: \.offset) { _, t in
                            Canvas { ctx, size in
                                FigureRenderer.draw(row.1, time: t, ctx: ctx, size: size, accent: .blue)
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

    func testRenderGallery() throws {
        let all = entries
        print("GALLERY count \(all.count) moves for \(allNames.count) names")
        let perPage = 14
        var page = 0
        for start in stride(from: 0, to: all.count, by: perPage) {
            let slice = all[start..<min(all.count, start + perPage)]
            let rows: [(String, Move, [Double])] = slice.map { e in
                let n = e.move.front.isEmpty ? e.move.frames.count : e.move.front.count
                let poses = min(n, 5)
                let times = (0..<poses).map { k in time(e.move, pose: k * (n - 1) / max(1, poses - 1), of: n) }
                return (e.names.joined(separator: " / "), e.move, times)
            }
            let renderer = ImageRenderer(content: Sheet(rows: rows))
            renderer.scale = 1.5
            guard let image = renderer.uiImage, let data = image.jpegData(compressionQuality: 0.72) else {
                XCTFail("Couldn't render page \(page)")
                continue
            }
            let b64 = data.base64EncodedString()
            print("GALLERY p\(page) BEGIN \(data.count)")
            var i = b64.startIndex
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p\(page) \(b64[i..<j])")
                i = j
            }
            print("GALLERY p\(page) END")
            page += 1
        }
        XCTAssertGreaterThan(page, 0)
    }
}
