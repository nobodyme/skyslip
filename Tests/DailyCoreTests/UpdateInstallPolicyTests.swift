import XCTest
@testable import DailyCore

final class UpdateInstallPolicyTests: XCTestCase {
    func testInstallsImmediatelyWhenIdleAndPanelQuiet() {
        let action = UpdateInstallPolicy.evaluate(
            isPanelBusy: false,
            hasOtherWindows: false,
            isScreenLocked: false,
            idleSeconds: 300
        )
        XCTAssertEqual(action, .installNow)
    }

    func testInstallsImmediatelyWhenScreenLockedAndPanelQuiet() {
        let action = UpdateInstallPolicy.evaluate(
            isPanelBusy: false,
            hasOtherWindows: false,
            isScreenLocked: true,
            idleSeconds: 0
        )
        XCTAssertEqual(action, .installNow)
    }

    func testWaitsRemainingTimeWhenActive() {
        let action = UpdateInstallPolicy.evaluate(
            isPanelBusy: false,
            hasOtherWindows: false,
            isScreenLocked: false,
            idleSeconds: 45
        )
        XCTAssertEqual(action, .wait(255))
    }

    func testClampsTinyRemainingTimeToOneSecond() {
        let action = UpdateInstallPolicy.evaluate(
            isPanelBusy: false,
            hasOtherWindows: false,
            isScreenLocked: false,
            idleSeconds: 299.6
        )
        XCTAssertEqual(action, .wait(1))
    }

    func testDefersWhenPanelIsBusyEvenIfIdleOrLocked() {
        XCTAssertEqual(
            UpdateInstallPolicy.evaluate(
                isPanelBusy: true,
                hasOtherWindows: false,
                isScreenLocked: true,
                idleSeconds: 600
            ),
            .wait(UpdateInstallPolicy.busyRecheckDelay)
        )
    }

    func testDefersWhenAnotherWindowIsVisible() {
        XCTAssertEqual(
            UpdateInstallPolicy.evaluate(
                isPanelBusy: false,
                hasOtherWindows: true,
                isScreenLocked: false,
                idleSeconds: 600
            ),
            .wait(UpdateInstallPolicy.busyRecheckDelay)
        )
    }

    func testCustomShortIdleThresholdCapsBusyRecheck() {
        XCTAssertEqual(
            UpdateInstallPolicy.evaluate(
                isPanelBusy: true,
                hasOtherWindows: false,
                isScreenLocked: false,
                idleSeconds: 10,
                idleThreshold: 3
            ),
            .wait(3)
        )
    }
}
