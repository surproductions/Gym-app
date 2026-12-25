import UIKit
import XCTest

/// Prints what's on the phone's screen into the test's log, so it can be looked at without a phone.
enum Gallery {
    /// Checks that run several times on one Mac give each its own numbers.
    static var page = Int(ProcessInfo.processInfo.environment["GALLERY_FROM"] ?? "") ?? 0

    static func shoot(_ name: String) {
        let full = XCUIScreen.main.screenshot().image
        let size = CGSize(width: full.size.width * 1.5, height: full.size.height * 1.5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
        guard let b64 = small.jpegData(compressionQuality: 0.6)?.base64EncodedString() else { return }
        print("GALLERY name p\(page) \(name)")
        // Twice: other lines of the log can land in the middle of one.
        for _ in 0..<2 {
            var i = b64.startIndex, n = 0
            while i < b64.endIndex {
                let j = b64.index(i, offsetBy: 3000, limitedBy: b64.endIndex) ?? b64.endIndex
                print("GALLERY p\(page) c\(n) \(b64[i..<j])")
                i = j
                n += 1
            }
        }
        page += 1
    }
}
