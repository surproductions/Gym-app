import XCTest

/// Taps, swipes, types and leaves the app at random, the way nobody plans to. Only runs in the "taps" check
/// (Tools/probe/taps.sh), which gives a seed and how many steps; a seed that breaks something breaks it again.
final class RandomTapsUITests: XCTestCase {

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Screens of other apps (photos, files, sharing) and the friends server: not what's being tested, or not to be touched.
    private let leaveAlone = ["sharing", "friend", "join", "cheer", "invite", "photo", "camera", "scan", "choose", "export", "import",
                              "restore", "share", "back up", "folder", "file", "install", "claude.ai", "console", "get a key"]
    private let typing = ["8", "12", "135", "0", "99999999999999999999", ",", ".", "12,5", "-", "Leg day 💪🏽", "\n", String(XCUIKeyboardKey.delete.rawValue)]

    func testRandomTaps() throws {
        let env = ProcessInfo.processInfo.environment
        guard let seed = env["TAPS_SEED"].flatMap(UInt64.init), let steps = env["TAPS"].flatMap(Int.init) else {
            throw XCTSkip("Only in the taps check")
        }
        continueAfterFailure = false
        // Xcode stops a test that takes too long, and says nothing about what it did. So this ends by itself before that.
        executionTimeAllowance = 1200
        let end = Date().addingTimeInterval(env["TAPS_SECONDS"].flatMap(Double.init) ?? 480)
        let app = XCUIApplication()
        app.launchArguments = ["-dbgOffline", "YES", "-dbgReset", "YES"]
        addUIInterruptionMonitor(withDescription: "Permissions") { alert in
            alert.buttons.element(boundBy: 0).tap()
            return true
        }
        app.launch()
        var dice = Dice(state: seed &* 0x9E37_79B9)
        var done: [String] = [] { didSet { print("TAP \(seed).\(done.count) \(done.last ?? "")") } }

        func fail(_ what: String) {
            XCTFail("Seed \(seed), step \(done.count): \(what). The last steps:\n" + done.suffix(15).joined(separator: "\n"))
        }

        for step in 1...steps where Date() < end {
            // A deep place after a while: start over from the top now and then.
            if step % 60 == 0 {
                app.terminate()
                app.launchArguments = ["-dbgOffline", "YES", "-dbgReset", "NO"]
                app.launch()
                done.append("started again")
            }
            guard app.state == .runningForeground || app.wait(for: .runningForeground, timeout: 5) else {
                return fail(app.state == .notRunning ? "the app stopped" : "the app isn't on screen (state \(app.state.rawValue))")
            }
            guard let screen = try? app.snapshot() else { return fail("the app doesn't answer") }
            var targets: [XCUIElementSnapshot] = [], keyboard = false
            let all: Set<XCUIElement.ElementType> = [.button, .cell, .switch, .toggle, .textField, .textView, .searchField, .slider,
                                                     .segmentedControl, .link, .image, .stepper, .pickerWheel, .menuItem]
            func look(_ e: XCUIElementSnapshot) {
                if e.elementType == .keyboard { keyboard = true; return }
                let name = e.label.lowercased()
                if all.contains(e.elementType), e.isEnabled, screen.frame.insetBy(dx: 2, dy: 30).contains(CGPoint(x: e.frame.midX, y: e.frame.midY)),
                   e.elementType != .image || !name.isEmpty, !leaveAlone.contains(where: { name.contains($0) }) {
                    targets.append(e)
                }
                e.children.forEach(look)
            }
            look(screen)

            func point(_ p: CGPoint) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
            }
            let anywhere = CGPoint(x: .random(in: 20...screen.frame.width - 20, using: &dice), y: .random(in: 80...screen.frame.height - 100, using: &dice))
            switch Int.random(in: 0..<100, using: &dice) {
            case ..<12 where keyboard:
                let text = typing.randomElement(using: &dice) ?? "8"
                done.append("type \(text.debugDescription)")
                app.typeText(text)
            case ..<72:
                guard let t = targets.randomElement(using: &dice) else { fallthrough }
                done.append("tap \(t.elementType.rawValue) “\(t.label.prefix(60))”")
                let p = point(CGPoint(x: t.frame.midX, y: t.frame.midY))
                // Twice, fast: what an impatient thumb does.
                if Int.random(in: 0..<8, using: &dice) == 0 { p.doubleTap() } else { p.tap() }
            case ..<84:
                done.append("scroll")
                let to = CGPoint(x: anywhere.x, y: .random(in: 80...screen.frame.height - 100, using: &dice))
                point(anywhere).press(forDuration: 0.02, thenDragTo: point(to))
            case ..<92:
                done.append("swipe sideways")
                let to = CGPoint(x: .random(in: 10...screen.frame.width - 10, using: &dice), y: anywhere.y)
                point(anywhere).press(forDuration: 0.02, thenDragTo: point(to))
            case ..<95:
                done.append("hold")
                point(anywhere).press(forDuration: 0.8)
            case ..<98:
                done.append("tap anywhere")
                point(anywhere).tap()
            default:
                done.append("leave and come back")
                XCUIDevice.shared.press(.home)
                app.activate()
            }
        }
        XCTAssertGreaterThan(done.count, 30, "Hardly anything was tapped")
        guard app.state == .runningForeground || app.wait(for: .runningForeground, timeout: 10) else { return fail("the app stopped") }
        print("PROBE taps: seed \(seed), \(done.count) steps without a problem")
    }
}
