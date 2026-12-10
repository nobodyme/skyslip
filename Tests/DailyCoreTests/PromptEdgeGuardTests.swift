import XCTest
@testable import DailyCore

final class PromptEdgeGuardTests: XCTestCase {
    private let settle = PromptEdgeGuard.settle

    func testAPromptNeverScrolledLetsTheFirstSwipeLeave() {
        // Arriving on a card and swiping back the way you came pages at once.
        var guardian = PromptEdgeGuard()
        XCTAssertTrue(guardian.mayLeave(at: 10, isWheel: false))
    }

    func testASwipeRightAfterReachingTheEndBouncesAndTheNextOneLeaves() {
        var guardian = PromptEdgeGuard()
        guardian.scrolled(at: 10)                 // the swipe that reads to the end
        guardian.continued(at: 10.8)              // its momentum, pinned at the end
        XCTAssertFalse(guardian.mayLeave(at: 11.1, isWheel: false), "the reflex swipe bounces")
        guardian.continued(at: 11.9)              // the bounce's own momentum
        XCTAssertTrue(guardian.mayLeave(at: 12.2, isWheel: false), "the swipe after the bounce moves on")
    }

    func testAPauseAtTheEndLetsTheNextSwipeLeave() {
        var guardian = PromptEdgeGuard()
        guardian.scrolled(at: 10)
        guardian.continued(at: 10.8)
        XCTAssertTrue(guardian.mayLeave(at: 10.8 + settle, isWheel: false))
    }

    func testScrollingBackIntoThePromptRearmsTheBounce() {
        var guardian = PromptEdgeGuard()
        guardian.scrolled(at: 10)
        XCTAssertFalse(guardian.mayLeave(at: 10.2, isWheel: false))
        guardian.scrolled(at: 10.6)               // read back up a little, then down again
        guardian.scrolled(at: 11.2)
        XCTAssertFalse(guardian.mayLeave(at: 11.4, isWheel: false), "reaching the end again bounces again")
    }

    func testAWheelSpunPastTheEndStopsThereUntilAPause() {
        var guardian = PromptEdgeGuard()
        guardian.scrolled(at: 10)
        // Turns 50 ms apart keep coming after the end: none of them leaves.
        for turn in 1...20 {
            XCTAssertFalse(guardian.mayLeave(at: 10 + 0.05 * Double(turn), isWheel: true), "turn \(turn)")
        }
        XCTAssertTrue(guardian.mayLeave(at: 11 + settle, isWheel: true), "a turn after a pause moves on")
    }

    func testResetForgetsThePrompt() {
        var guardian = PromptEdgeGuard()
        guardian.scrolled(at: 10)
        guardian.reset()
        XCTAssertTrue(guardian.mayLeave(at: 10.1, isWheel: false))
    }
}
