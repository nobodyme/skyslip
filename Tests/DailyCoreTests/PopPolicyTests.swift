import XCTest
@testable import DailyCore

final class PopPolicyTests: XCTestCase {
    func testANewDayIsUnreadAndPopsOnce() {
        XCTAssertTrue(PopPolicy.isUnread(feedDate: "2026-11-29", lastSeen: nil))
        XCTAssertTrue(PopPolicy.isUnread(feedDate: "2026-11-29", lastSeen: "2026-11-28"))
        XCTAssertTrue(PopPolicy.shouldPeek(feedDate: "2026-11-29", lastSeen: "2026-11-28", lastPeeked: "2026-11-28"))
        // Already popped today, not opened yet: the pill stays, no second pop.
        XCTAssertFalse(PopPolicy.shouldPeek(feedDate: "2026-11-29", lastSeen: "2026-11-28", lastPeeked: "2026-11-29"))
    }

    func testAnOpenedDayNeitherPopsNorCountsAsUnread() {
        XCTAssertFalse(PopPolicy.isUnread(feedDate: "2026-11-29", lastSeen: "2026-11-29"))
        XCTAssertFalse(PopPolicy.shouldPeek(feedDate: "2026-11-29", lastSeen: "2026-11-29", lastPeeked: nil))
    }

    func testAnOlderFeedAfterANewerOneStaysQuiet() {
        // A stale CDN copy after the person already read a newer day.
        XCTAssertFalse(PopPolicy.isUnread(feedDate: "2026-11-28", lastSeen: "2026-11-29"))
        XCTAssertFalse(PopPolicy.shouldPeek(feedDate: "2026-11-28", lastSeen: "2026-11-27", lastPeeked: "2026-11-29"))
    }

    func testDatesCompareAcrossMonthsAndYears() {
        XCTAssertTrue(PopPolicy.isUnread(feedDate: "2026-12-01", lastSeen: "2026-11-30"))
        XCTAssertTrue(PopPolicy.isUnread(feedDate: "2027-01-01", lastSeen: "2026-12-31"))
    }
}

final class PreferencesTests: XCTestCase {
    private func fresh() -> Preferences {
        let name = "daily-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return Preferences(defaults: defaults)
    }

    func testRemembersTheChosenView() {
        let preferences = fresh()
        XCTAssertEqual(preferences.viewMode, .cards, "Cards until someone picks List")
        preferences.viewMode = .list
        XCTAssertEqual(preferences.viewMode, .list)
    }

    func testFirstLaunchIsTrueOnlyOnce() {
        let preferences = fresh()
        XCTAssertTrue(preferences.isFirstLaunch())
        XCTAssertFalse(preferences.isFirstLaunch())
    }

    func testResetForgetsWhatWasRead() {
        let preferences = fresh()
        preferences.lastSeenDate = "2026-11-29"
        preferences.lastPeekedDate = "2026-11-29"
        preferences.resetReadState()
        XCTAssertNil(preferences.lastSeenDate)
        XCTAssertNil(preferences.lastPeekedDate)
    }

    func testRemembersWhenANewDayWasFirstSeen() {
        let preferences = fresh()
        let first = Date(timeIntervalSince1970: 1_000)
        preferences.noteNewestDay("2026-11-30", at: first)
        // Seen again later, or an older day from a stale copy: keep the first time.
        preferences.noteNewestDay("2026-11-30", at: Date(timeIntervalSince1970: 2_000))
        preferences.noteNewestDay("2026-11-29", at: Date(timeIntervalSince1970: 3_000))
        XCTAssertEqual(preferences.newestDay, "2026-11-30")
        XCTAssertEqual(preferences.newestDaySeenAt, first)

        let next = Date(timeIntervalSince1970: 4_000)
        preferences.noteNewestDay("2026-12-01", at: next)
        XCTAssertEqual(preferences.newestDay, "2026-12-01")
        XCTAssertEqual(preferences.newestDaySeenAt, next)
    }
}

final class ColourTests: XCTestCase {
    /// The blog's dark-mode posters are `color-mix(in oklab, <shade> 86%, #000)`.
    /// Expected values are what Chrome computed on the live Daily page.
    func testMatchesTheBlogsDarkModePosters() {
        XCTAssertEqual(RGB(hex: "#2C47D8").mixedWithBlack(keeping: RGB.darkModeMix).hex, "#2238B0")
        XCTAssertEqual(RGB(hex: "#F06A24").mixedWithBlack(keeping: RGB.darkModeMix).hex, "#C4551B")
        XCTAssertEqual(RGB(hex: "#5A5F6B").mixedWithBlack(keeping: RGB.darkModeMix).hex, "#484C56")
    }

    func testHexRoundTrips() {
        XCTAssertEqual(RGB(hex: "#F3C53A").hex, "#F3C53A")
        XCTAssertEqual(RGB(hex: "bogus").hex, "#000000")
    }
}
