import XCTest
@testable import GymLog

/// When the small floating timer takes over from the clock in the workout card.
final class CardClockTests: XCTestCase {
    private var clock = CardClock()

    override func setUp() {
        clock = CardClock()
        clock.listTop = 150
    }

    /// Lets what the clock put off until the next moment happen.
    private func settle() {
        let next = expectation(description: "next moment")
        DispatchQueue.main.async { next.fulfill() }
        wait(for: [next], timeout: 2)
    }

    func testScrollingPastTheCard() {
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        XCTAssertFalse(clock.isHidden)
        clock.moved(bottom: 120, live: false)
        XCTAssertTrue(clock.isHidden)
        clock.moved(bottom: 290, live: false)
        XCTAssertFalse(clock.isHidden)
    }

    /// A quick flick: the list lets go of the card before it could tell that it's gone. A workout started down there
    /// has no card in the list yet, so the floating timer has to know from the day card.
    func testFlickThenStartFurtherDown() {
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        clock.left(live: false); settle()
        XCTAssertTrue(clock.isHidden, "The card is gone without a word")
        clock.isLive = true
        XCTAssertTrue(clock.isHidden)
        // Back at the top, the workout card comes in with its own clock.
        clock.came(live: true); clock.moved(bottom: 280, live: true)
        XCTAssertFalse(clock.isHidden)
    }

    /// Back at the very same spot, the card doesn't tell again: nothing has changed for it.
    func testCardBackAtTheSameSpot() {
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        clock.left(live: false); settle()
        clock.came(live: false)
        XCTAssertFalse(clock.isHidden)
    }

    func testStartingAtTheTopNeverHidesTheClock() {
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        clock.isLive = true
        clock.came(live: true); clock.moved(bottom: 280, live: true)
        // The day card slides out after the workout card has come in.
        clock.moved(bottom: 20, live: false); clock.left(live: false); settle()
        XCTAssertFalse(clock.isHidden)
    }

    func testAnotherDaysCardSlidesIn() {
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        clock.came(live: false); clock.moved(bottom: 300, live: false)
        clock.left(live: false); settle()
        XCTAssertFalse(clock.isHidden, "Two cards, and only one has left")
    }

    /// The cards go along when another tab opens, but nothing has scrolled.
    func testAnotherTab() {
        clock.isLive = true
        clock.came(live: true); clock.moved(bottom: 280, live: true)
        clock.left(live: true); clock.isShowing = false; settle()
        XCTAssertFalse(clock.isHidden)
        clock.isShowing = true; clock.came(live: true)
        XCTAssertFalse(clock.isHidden)
    }
}
