import Foundation
import XCTest
@testable import DailyCore

/// The fixture is a real `latest.json` built by the blog: 23 to 29 November 2026.
final class FeedTests: XCTestCase {
    private func fixture() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "latest", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testDecodesTheLastWeek() throws {
        let feed = try Feed.decode(fixture())
        XCTAssertEqual(feed.version, 1)
        XCTAssertEqual(feed.days.map(\.date), ["2026-11-29", "2026-11-28", "2026-11-27", "2026-11-26", "2026-11-25", "2026-11-24", "2026-11-23"])
        XCTAssertEqual(feed.latest.date, "2026-11-29")
        XCTAssertEqual(feed.latest.url.absoluteString, "https://thecuriousengineer.dev/daily/2026-11-29/")
        XCTAssertEqual(feed.latest.sections.map(\.heading), ["Top story", "Builders", "Model launches", "Product launches", "Business", "Prompts of the day"])
        XCTAssertEqual(feed.latest.count, 15)
        XCTAssertEqual(feed.earlier?.date, "2026-11-22")
    }

    func testTopStoryIsTheFirstStoryNotAPrompt() throws {
        let top = try XCTUnwrap(Feed.decode(fixture()).latest.topStory)
        XCTAssertEqual(top.section.heading, "Top story")
        XCTAssertEqual(top.item.handle, "poteto")
        XCTAssertFalse(top.item.isPrompt)
    }

    func testCardsCountThroughTheDayAndCycleShadesWithinTheirSection() throws {
        let cards = try Feed.decode(fixture()).latest.cards
        let builders = cards.filter { $0.section.heading == "Builders" }
        XCTAssertEqual(builders.count, 9)
        XCTAssertEqual(cards[0].position, "1 / \(cards.count)")
        XCTAssertEqual(cards[0].number, "01")
        let firstBuilder = try XCTUnwrap(cards.firstIndex { $0.section.heading == "Builders" })
        XCTAssertEqual(builders[0].position, "\(firstBuilder + 1) / \(cards.count)", "counts on from the sections before it")
        XCTAssertEqual(builders[0].number, String(format: "%02d", firstBuilder + 1))
        // Like the blog's nth-child(4n + …): base, lighter, deeper, palest, then base again.
        XCTAssertEqual(builders.map(\.shade), [
            "#F06A24", "#F59A5C", "#D9611F", "#FBBF8A",
            "#F06A24", "#F59A5C", "#D9611F", "#FBBF8A",
            "#F06A24",
        ])
        XCTAssertEqual(cards.filter(\.item.isPrompt).map(\.position), ["\(cards.count - 1) / \(cards.count)", "\(cards.count) / \(cards.count)"])
    }

    func testOnlyPostersWithDarkTextKeepTheirFullColour() throws {
        let cards = try Feed.decode(fixture()).latest.cards
        let builder = try XCTUnwrap(cards.first { $0.section.heading == "Builders" })
        let top = try XCTUnwrap(cards.first { $0.section.heading == "Top story" })
        XCTAssertTrue(builder.section.hasDarkInk)
        XCTAssertFalse(top.section.hasDarkInk)
        XCTAssertEqual(builder.poster, RGB(hex: builder.shade), "dark text: not darkened")
        XCTAssertEqual(top.poster, RGB(hex: top.shade).mixedWithBlack(keeping: RGB.darkModeMix))
    }

    func testPagesBackThroughTheWeekThenToTheBlog() throws {
        let feed = try Feed.decode(fixture())
        XCTAssertEqual(feed.older(than: 0), .day(1))
        XCTAssertEqual(feed.older(than: 5), .day(6))
        XCTAssertEqual(feed.older(than: 6), .blog(Feed.DayLink(date: "2026-11-22", url: URL(string: "https://thecuriousengineer.dev/daily/2026-11-22/")!)))
        XCTAssertNil(feed.newer(than: 0), "today is the newest")
        XCTAssertEqual(feed.newer(than: 1), 0)
        XCTAssertEqual(feed.newer(than: 6), 5)
    }

    func testTheFirstEverWeekHasNothingBeforeIt() throws {
        let json = """
        {"version":1,"earlier":null,"days":[{"date":"2026-11-19","url":"https://example.com/d/","sections":[
          {"heading":"Top story","shades":["#2C47D8"],"ink":"#FFFFFF",
           "items":[{"kind":"story","title":"T","handle":"h","url":"https://x.com/h/status/1","extras":[]}]}]}]}
        """
        let feed = try Feed.decode(Data(json.utf8))
        XCTAssertEqual(feed.older(than: 0), .none)
    }

    func testIgnoresFieldsItDoesntKnow() throws {
        let json = """
        {"version":1,"newField":true,"days":[{"date":"2026-12-01","url":"https://example.com/d/","mood":"good",
         "sections":[{"heading":"Top story","shades":["#2C47D8"],"ink":"#FFFFFF","extra":1,
           "items":[{"kind":"story","title":"T","handle":"h","url":"https://x.com/h/status/1","extras":[],"likes":3}]}]}]}
        """
        let feed = try Feed.decode(Data(json.utf8))
        XCTAssertEqual(feed.latest.count, 1)
        XCTAssertNil(feed.earlier)
        XCTAssertNil(feed.latest.sections[0].items[0].gist)
    }

    func testRefusesANewerFormat() {
        let json = #"{"version":2,"days":[]}"#
        XCTAssertThrowsError(try Feed.decode(Data(json.utf8))) { error in
            XCTAssertEqual(error as? Feed.DecodeError, .unsupportedVersion(2))
        }
    }

    func testRefusesAnEmptyDay() {
        let json = #"{"version":1,"days":[]}"#
        XCTAssertThrowsError(try Feed.decode(Data(json.utf8))) { error in
            XCTAssertEqual(error as? Feed.DecodeError, .empty)
        }
    }

    func testFormatsDaysLikeTheBlog() {
        XCTAssertEqual(DayFormat.weekday("2026-11-29"), "Sunday")
        XCTAssertEqual(DayFormat.weekdayShort("2026-11-28"), "Sat")
        XCTAssertEqual(DayFormat.dayMonth("2026-11-29"), "29 November")
    }
}
