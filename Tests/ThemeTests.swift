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

    private final class Sizes { var page: DynamicTypeSize?, sheet: DynamicTypeSize? }

    private struct Reader: View {
        @Environment(\.dynamicTypeSize) private var size
        let seen: (DynamicTypeSize) -> Void
        var body: some View { Text("Text").onAppear { seen(size) }.onChange(of: size) { seen($1) } }
    }

    private struct PageAndSheet: View {
        let sizes: Sizes
        var body: some View {
            Reader { sizes.page = $0 }.sheet(isPresented: .constant(true)) { Reader { sizes.sheet = $0 } }
        }
    }

    /// iOS's biggest text stops at a size the screens have room for, on a page and in a window on top of it.
    func testTheBiggestTextHasALimit() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), sizes = Sizes()
        window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.rootViewController = UIHostingController(rootView: PageAndSheet(sizes: sizes))
        window.makeKeyAndVisible()
        let until = Date.now + 20
        while sizes.sheet == nil, Date.now < until { RunLoop.main.run(until: .now + 0.1) }
        XCTAssertEqual(sizes.page, .accessibility5)
        XCTAssertEqual(sizes.sheet, .accessibility5)

        AppAppearance.limitText(in: window, chosen: .accessibilityExtraExtraExtraLarge)
        RunLoop.main.run(until: .now + 1)
        XCTAssertEqual(sizes.page, .accessibility1)
        XCTAssertEqual(sizes.sheet, .accessibility1)

        // An ordinary size is left as it is.
        AppAppearance.limitText(in: window, chosen: .large)
        XCTAssertFalse(window.traitOverrides.contains(UITraitPreferredContentSizeCategory.self))
        window.isHidden = true
        window.rootViewController = nil
    }
}
