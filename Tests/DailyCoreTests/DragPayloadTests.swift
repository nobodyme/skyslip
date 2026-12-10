import DailyCore
import Foundation
import XCTest

final class DragPayloadTests: XCTestCase {
    private func item(kind: String, title: String, url: String = "https://x.com/author/status/1") throws -> Feed.Item {
        let payload: [String: Any] = [
            "kind": kind,
            "title": title,
            "gist": "Why it matters.",
            "handle": "author",
            "url": url,
            "extras": [["label": "Paper", "url": "https://arxiv.org/abs/1"]],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try JSONDecoder().decode(Feed.Item.self, from: data)
    }

    func testStoryDropsAsHeadlineAndLink() throws {
        let payload = DragPayload(try item(kind: "story", title: "Anthropic ships a model"))
        XCTAssertEqual(payload.title, "Anthropic ships a model")
        XCTAssertEqual(payload.url, URL(string: "https://x.com/author/status/1"))
        XCTAssertEqual(payload.plainText, "Anthropic ships a model — https://x.com/author/status/1")
        XCTAssertEqual(payload.html, "<a href=\"https://x.com/author/status/1\">Anthropic ships a model</a>")
    }

    func testStoryLeavesOutTheGistAndExtras() throws {
        let payload = DragPayload(try item(kind: "story", title: "Headline"))
        XCTAssertFalse(payload.plainText.contains("Why it matters"))
        XCTAssertFalse(payload.plainText.contains("arxiv"))
        XCTAssertFalse(payload.html?.contains("Why it matters") ?? true)
    }

    func testLinkNameDropsTheClosingFullStop() throws {
        let sentence = DragPayload(try item(kind: "story", title: "Reverts fell by two thirds."))
        XCTAssertEqual(sentence.linkName, "Reverts fell by two thirds")
        XCTAssertEqual(sentence.title, "Reverts fell by two thirds.")
        XCTAssertEqual(DragPayload(try item(kind: "story", title: "Wait for it...")).linkName, "Wait for it...")
        XCTAssertEqual(DragPayload(try item(kind: "story", title: "No stop")).linkName, "No stop")
    }

    func testCodeIsPlainInEveryForm() throws {
        let payload = DragPayload(try item(kind: "story", title: "`uv` 1.0 is out"))
        XCTAssertEqual(payload.title, "uv 1.0 is out")
        XCTAssertEqual(payload.plainText, "uv 1.0 is out — https://x.com/author/status/1")
        XCTAssertEqual(payload.html, "<a href=\"https://x.com/author/status/1\">uv 1.0 is out</a>")
    }

    func testHTMLIsEscaped() throws {
        let payload = DragPayload(try item(kind: "story", title: "<script> & \"quotes\"", url: "https://x.com/a?b=1&c=2"))
        XCTAssertEqual(payload.html, "<a href=\"https://x.com/a?b=1&amp;c=2\">&lt;script&gt; &amp; &quot;quotes&quot;</a>")
        // Plain text stays as it is.
        XCTAssertEqual(payload.plainText, "<script> & \"quotes\" — https://x.com/a?b=1&c=2")
    }

    func testPromptDropsAsItsTextOnly() throws {
        let payload = DragPayload(try item(kind: "prompt", title: "Rewrite this with `rg` instead of grep"))
        XCTAssertEqual(payload.title, "Rewrite this with rg instead of grep")
        XCTAssertEqual(payload.plainText, "Rewrite this with rg instead of grep")
        XCTAssertNil(payload.url)
        XCTAssertNil(payload.html)
    }

    func testUnsafeLinkDropsAsTextOnly() throws {
        let payload = DragPayload(try item(kind: "story", title: "Headline", url: "http://x.com/a"))
        XCTAssertNil(payload.url)
        XCTAssertNil(payload.html)
        XCTAssertEqual(payload.plainText, "Headline")
    }
}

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
