import UIKit
import XCTest
@testable import GymLog

/// Draws every exercise animation the way the app does onto contact sheets and prints them into the test log (as base64
/// JPEG between GALLERY markers), so they can be looked at without a phone.
@MainActor
final class AnimationGalleryTests: XCTestCase {
    private let cell = 170

    /// Four pictures of each: the start, on the way, the far end, and the far end from the other side of the slow turn.
    func testRenderGallery() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn")
        let ids = FigLibrary.ids, perRow = 3, rows = 8
        print("GALLERY count \(ids.count) animations")
        var page = 0
        for start in stride(from: 0, to: ids.count, by: perRow * rows) {
            let slice = Array(ids[start..<min(ids.count, start + perRow * rows)])
            // Light and dark by turns.
            let dark = page % 2 == 1
            try draw(page: page, size: CGSize(width: CGFloat(perRow * (cell * 4 + 12)), height: CGFloat(rows * (cell + 18))), dark: dark) {
                for (i, id) in slice.enumerated() {
                    let move = try XCTUnwrap(FigLibrary.move(id), id)
                    let at = CGPoint(x: CGFloat(i % perRow * (cell * 4 + 12)), y: CGFloat(i / perRow * (cell + 18)))
                    let far = Double(move.best), s = Double(move.seconds)
                    let times = move.progress == nil ? [0, s * 0.25, s * 0.5, s * 0.75] : [0, far * 0.55, far]
                    let film = try XCTUnwrap(Film(move, artist, at: times, size: cell, dark: dark, columns: times.count), id)
                    UIImage(cgImage: film.image).draw(in: CGRect(x: at.x, y: at.y + 16, width: CGFloat(cell * times.count), height: CGFloat(cell)))
                    if move.progress != nil {
                        let side = try XCTUnwrap(Film(move.seen(move.yaw + move.swing, swing: move.swing, pitch: move.pitch), artist, at: [far], size: cell, dark: dark), id)
                        UIImage(cgImage: side.image).draw(in: CGRect(x: at.x + CGFloat(cell * 3), y: at.y + 16, width: CGFloat(cell), height: CGFloat(cell)))
                    }
                    (id as NSString).draw(at: CGPoint(x: at.x + 4, y: at.y), withAttributes: [.font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: dark ? UIColor.white : UIColor.black])
                }
            }
            page += 1
        }
        XCTAssertGreaterThan(page, 0)
    }

    /// The bench and cable exercises large, from both ends of the slow turn. Page 90.
    func testRenderCloseUps() throws {
        let artist = try XCTUnwrap(FigureArtist(), "The figure can't be drawn")
        let ids = ["bench press", "incline dumbbell press", "lat pulldown", "seated cable row"], size = 380
        try draw(page: 90, size: CGSize(width: CGFloat(size * 3), height: CGFloat(size * ids.count)), dark: true) {
            for (row, id) in ids.enumerated() {
                let move = try XCTUnwrap(FigLibrary.move(id), id)
                for (column, turn) in [-move.swing, 0, move.swing].enumerated() {
                    let seen = move.seen(move.yaw + turn, swing: move.swing, pitch: move.pitch)
                    let film = try XCTUnwrap(Film(seen, artist, at: [Double(move.best) * Double(column) / 2], size: size), id)
                    UIImage(cgImage: film.image).draw(in: CGRect(x: CGFloat(column * size), y: CGFloat(row * size), width: CGFloat(size), height: CGFloat(size)))
                }
            }
        }
    }

    /// Draws a page and prints it as numbered base64 pieces between GALLERY markers, twice: other log lines can land in the
    /// middle of the output and swallow a piece, and the second copy fills it in.
    private func draw(page: Int, size: CGSize, dark: Bool, _ content: () throws -> Void) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var failure: Error?
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            (dark ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.96, alpha: 1)).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            do { try content() } catch { failure = error }
        }
        if let failure { throw failure }
        let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.72), "page \(page)")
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
}
