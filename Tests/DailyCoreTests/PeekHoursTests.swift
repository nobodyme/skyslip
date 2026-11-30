import XCTest
@testable import DailyCore

final class PeekHoursTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    // The blog publishes Monday's Daily at about 03:35 UTC on Monday.
    private let published = "2026-11-30T03:35:00Z"

    func testIndiaPeeksAsItLands() {
        let india = calendar("Asia/Kolkata") // 9:05am
        XCTAssertTrue(PopPolicy.isPeekHour(utc(published), calendar: india))
        XCTAssertEqual(PopPolicy.nextPeekTime(after: utc(published), calendar: india), utc(published))
    }

    func testNewYorkWaitsForMondayMorning() {
        let newYork = calendar("America/New_York") // Sunday 10:35pm
        XCTAssertFalse(PopPolicy.isPeekHour(utc(published), calendar: newYork))
        XCTAssertEqual(PopPolicy.nextPeekTime(after: utc(published), calendar: newYork), utc("2026-11-30T10:00:00Z"), "Monday 5am in New York")
    }

    func testSanFranciscoEveningWaitsToo() {
        let sanFrancisco = calendar("America/Los_Angeles") // Sunday 7:35pm
        XCTAssertFalse(PopPolicy.isPeekHour(utc(published), calendar: sanFrancisco))
        XCTAssertEqual(PopPolicy.nextPeekTime(after: utc(published), calendar: sanFrancisco), utc("2026-11-30T13:00:00Z"), "Monday 5am in San Francisco")
    }

    func testBeforeDawnWaitsForTheSameMorning() {
        let london = calendar("Europe/London") // 3:35am
        XCTAssertFalse(PopPolicy.isPeekHour(utc(published), calendar: london))
        XCTAssertEqual(PopPolicy.nextPeekTime(after: utc(published), calendar: london), utc("2026-11-30T05:00:00Z"))
    }

    func testSydneyAfternoonPeeks() {
        XCTAssertTrue(PopPolicy.isPeekHour(utc(published), calendar: calendar("Australia/Sydney"))) // 2:35pm
    }

    func testTheWindowEdges() {
        let india = calendar("Asia/Kolkata")
        XCTAssertFalse(PopPolicy.isPeekHour(utc("2026-11-29T23:29:00Z"), calendar: india), "4:59am")
        XCTAssertTrue(PopPolicy.isPeekHour(utc("2026-11-29T23:30:00Z"), calendar: india), "5:00am")
        XCTAssertTrue(PopPolicy.isPeekHour(utc("2026-11-30T12:29:00Z"), calendar: india), "5:59pm")
        XCTAssertFalse(PopPolicy.isPeekHour(utc("2026-11-30T12:30:00Z"), calendar: india), "6:00pm")
    }

    func testAcrossTheClocksGoingForward() {
        // US clocks go forward at 2am on 8 March 2026; 5am that morning is EDT.
        let newYork = calendar("America/New_York")
        XCTAssertEqual(PopPolicy.nextPeekTime(after: utc("2026-03-08T03:35:00Z"), calendar: newYork), utc("2026-03-08T09:00:00Z"))
    }
}
