import XCTest
@testable import GymLog

/// iOS sometimes refuses to change the app's icon and does it a moment later.
@MainActor
final class IconChangeTests: XCTestCase {
    private func change(refusing times: Int) async -> (done: Bool, asked: Int) {
        var asked = 0
        let done = await ThemeSettings.keepTrying(waits: [0.01, 0.01, 0.01]) {
            asked += 1
            if asked <= times { throw POSIXError(.EAGAIN) }
        }
        return (done, asked)
    }

    func testTheIconIsAskedForAgainWhenIOSRefuses() async {
        let first = await change(refusing: 0)
        XCTAssertTrue(first.done)
        XCTAssertEqual(first.asked, 1, "Once is enough when it works")
        let third = await change(refusing: 2)
        XCTAssertTrue(third.done)
        XCTAssertEqual(third.asked, 3)
        let never = await change(refusing: 100)
        XCTAssertFalse(never.done, "It has to say so in the end")
        XCTAssertEqual(never.asked, 4)
    }
}
