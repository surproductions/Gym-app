import UIKit
import XCTest
@testable import GymLog

/// Several photos of one meal, on their way to Claude.
final class MealPhotoTests: XCTestCase {
    private func picture(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { c in
            UIColor.orange.setFill()
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func types(_ content: [[String: Any]]) -> [String] { content.compactMap { $0["type"] as? String } }

    func testEveryPhotoIsSentBeforeTheQuestion() throws {
        let content = NutritionService.mealContent(images: [picture(300, 200), picture(200, 300), picture(50, 50)], description: "rice")
        XCTAssertEqual(types(content), ["image", "image", "image", "text"])
        let text = try XCTUnwrap(content.last?["text"] as? String)
        XCTAssertTrue(text.contains("There are 3 photos"))
        XCTAssertTrue(text.contains("Count each food once"))
        XCTAssertTrue(text.contains("rice"))
    }

    func testOnePhotoOrNone() throws {
        let one = NutritionService.mealContent(images: [picture(300, 200)], description: "")
        XCTAssertEqual(types(one), ["image", "text"])
        XCTAssertFalse(try XCTUnwrap(one.last?["text"] as? String).contains("There are"))
        XCTAssertEqual(types(NutritionService.mealContent(images: [], description: "two eggs")), ["text"])
    }

    func testPhotosAreMadeSmaller() throws {
        let content = NutritionService.mealContent(images: [picture(4032, 3024)], description: "")
        let source = try XCTUnwrap(content.first?["source"] as? [String: Any])
        let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(source["data"] as? String)))
        let sent = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(max(sent.width, sent.height), 1568)
        XCTAssertEqual(min(sent.width, sent.height), 1176)
    }
}
