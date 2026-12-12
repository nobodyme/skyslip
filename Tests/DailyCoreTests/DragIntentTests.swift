import DailyCore
import Foundation
import XCTest

final class DragIntentTests: XCTestCase {
    private func intent(_ dx: Double, _ dy: Double, outside: Bool = false, pages: Bool = true, from current: DragIntent = .press) -> DragIntent {
        DragIntent.of(dx: dx, dy: dy, isOutsidePanel: outside, pages: pages, current: current)
    }

    func testWithinTheSlopIsAClick() {
        XCTAssertEqual(intent(0, 0), .press)
        XCTAssertEqual(intent(5, -5), .press)
        XCTAssertEqual(intent(5, 5, pages: false), .press)
    }

    func testUpOrDownOnACardPages() {
        XCTAssertEqual(intent(0, 6), .page)
        XCTAssertEqual(intent(3, -40), .page)
        // A diagonal pages: up and down is what a card does.
        XCTAssertEqual(intent(10, 10), .page)
    }

    func testSidewaysOnACardTakesItOut() {
        XCTAssertEqual(intent(6, 0), .dragOut)
        XCTAssertEqual(intent(-20, 8), .dragOut)
    }

    func testAnyDragOnARowTakesItOut() {
        XCTAssertEqual(intent(0, 6, pages: false), .dragOut)
        XCTAssertEqual(intent(0, -30, pages: false), .dragOut)
        XCTAssertEqual(intent(7, 0, pages: false), .dragOut)
    }

    func testCarryingACardPastThePanelsEdgeTakesItOut() {
        XCTAssertEqual(intent(0, 200, from: .page), .page)
        XCTAssertEqual(intent(0, 260, outside: true, from: .page), .dragOut)
    }

    func testOnceDecidedItStays() {
        // Paging doesn't turn into a drag out by moving sideways inside the panel.
        XCTAssertEqual(intent(80, 10, from: .page), .page)
        // A drag out doesn't come back by returning to the panel.
        XCTAssertEqual(intent(0, 0, from: .dragOut), .dragOut)
    }
}
