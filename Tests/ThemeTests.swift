import SwiftUI
import XCTest
@testable import GymLog

/// Picking a theme changes how a page looks, and nothing else.
@MainActor
final class ThemeTests: XCTestCase {
    private var saved: Any?

    override func setUp() async throws { saved = UserDefaults.standard.object(forKey: ThemeSettings.key) }
    override func tearDown() async throws { UserDefaults.standard.set(saved, forKey: ThemeSettings.key) }

    private final class Count { var made = 0 }

    private struct Page: View {
        let count: Count
        var body: some View { List { Text("Row") }.onAppear { count.made += 1 } }
    }

    /// A page made again is scrolled back to the top, and what was open on it closes.
    func testAThemeDoesntMakeThePageAgain() throws {
        UserDefaults.standard.set(Theme.classic.id, forKey: ThemeSettings.key)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), count = Count()
        window.rootViewController = UIHostingController(rootView: Page(count: count).themedBackground())
        window.isHidden = false
        RunLoop.main.run(until: .now + 0.5)
        for theme in Theme.all {
            UserDefaults.standard.set(theme.id, forKey: ThemeSettings.key)
            RunLoop.main.run(until: .now + 0.1)
        }
        XCTAssertEqual(count.made, 1)
        window.isHidden = true
        window.rootViewController = nil
    }
}
