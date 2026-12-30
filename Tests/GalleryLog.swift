import UIKit

/// Prints pictures into the test log, as base64 JPEG in numbered pieces, so the screens can be looked at without a phone.
/// The unit tests and the UI tests both use this.
enum GalleryLog {
    /// Checks that run several times on one Mac give each its own numbers.
    static var page = Int(ProcessInfo.processInfo.environment["GALLERY_FROM"] ?? "") ?? 0

    /// False when there's no picture.
    @discardableResult
    static func add(_ image: UIImage, _ name: String, quality: CGFloat) -> Bool {
        guard let b64 = image.jpegData(compressionQuality: quality)?.base64EncodedString() else { return false }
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
        return true
    }
}
