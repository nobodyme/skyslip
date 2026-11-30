import XCTest
@testable import DailyCore

final class PollScheduleTests: XCTestCase {
    private func utc(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text)!
    }

    private func minutes(from now: Date, to date: Date) -> Double { date.timeIntervalSince(now) / 60 }

    func testChecksEvery30MinutesBeforeAnyDay() {
        let now = utc("2026-12-01T03:00:00Z")
        XCTAssertEqual(minutes(from: now, to: PollSchedule.nextCheck(after: now, newestDay: nil, seenAt: nil)), 30)
    }

    func testRestsAfterANewDaySeenAsItLands() {
        // Published 03:35 UTC and seen within the half hour.
        let seen = utc("2026-12-01T03:40:00Z")
        let next = PollSchedule.nextCheck(after: seen, newestDay: "2026-12-01", seenAt: seen)
        XCTAssertEqual(next, utc("2026-12-01T23:40:00Z"), "20 hours after it was seen")
    }

    func testAnUnchangedFeedDuringTheRestKeepsResting() {
        // A wake at lunchtime gets a 304; the timer still rests until the evening.
        let seen = utc("2026-12-01T03:40:00Z")
        let now = utc("2026-12-01T12:00:00Z")
        XCTAssertEqual(PollSchedule.nextCheck(after: now, newestDay: "2026-12-01", seenAt: seen), utc("2026-12-01T23:40:00Z"))
    }

    func testADaySeenLateDoesNotPushBackTheNextMorning() {
        // The Mac slept all morning and first saw the day at 14:00 UTC. 20 hours
        // would be 10:00 tomorrow, after the next day lands; stop at midnight UTC.
        let seen = utc("2026-12-01T14:00:00Z")
        XCTAssertEqual(PollSchedule.nextCheck(after: seen, newestDay: "2026-12-01", seenAt: seen), utc("2026-12-02T00:00:00Z"))
    }

    func testOnceTheRestIsOverChecksEvery30MinutesUntilTheNextDay() {
        let seen = utc("2026-12-01T03:40:00Z")
        // The next day is late: still waiting at 05:00 the day after.
        let now = utc("2026-12-02T05:00:00Z")
        XCTAssertEqual(minutes(from: now, to: PollSchedule.nextCheck(after: now, newestDay: "2026-12-01", seenAt: seen)), 30)
    }

    func testAnOldCachedDayChecksSoon() {
        // Launched after a week away: the cached day is long past.
        let now = utc("2026-12-08T09:00:00Z")
        let seen = utc("2026-12-01T03:40:00Z")
        XCTAssertEqual(minutes(from: now, to: PollSchedule.nextCheck(after: now, newestDay: "2026-12-01", seenAt: seen)), 30)
    }

    func testNeverSoonerThan30Minutes() {
        // The rest ends in 10 minutes: wait the usual 30.
        let seen = utc("2026-12-01T03:40:00Z")
        let now = utc("2026-12-01T23:30:00Z")
        XCTAssertEqual(minutes(from: now, to: PollSchedule.nextCheck(after: now, newestDay: "2026-12-01", seenAt: seen)), 30)
    }

    func testABadDateFallsBackTo30Minutes() {
        let now = utc("2026-12-01T03:40:00Z")
        XCTAssertEqual(minutes(from: now, to: PollSchedule.nextCheck(after: now, newestDay: "soon", seenAt: now)), 30)
    }
}
