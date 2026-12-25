import UIKit
import XCTest

/// Prints what's on the phone's screen into the test's log, so it can be looked at without a phone.
enum Gallery {
    static func shoot(_ name: String) {
        let full = XCUIScreen.main.screenshot().image
        let size = CGSize(width: full.size.width * 1.5, height: full.size.height * 1.5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
        GalleryLog.add(small, name, quality: 0.6)
    }
}
