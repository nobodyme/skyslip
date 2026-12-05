import DailyCore
import Foundation
import XCTest

final class CardLayoutTests: XCTestCase {
    private func item(kind: String, title: String) throws -> Feed.Item {
        let payload: [String: Any] = [
            "kind": kind,
            "title": title,
            "gist": "Why it matters.",
            "handle": "author",
            "url": "https://x.com/author/status/1",
            "extras": [],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try JSONDecoder().decode(Feed.Item.self, from: data)
    }

    func testShortPromptStaysStandardPoster() throws {
        XCTAssertEqual(CardLayout.of(try item(kind: "prompt", title: "be empirical")), .standard)
        XCTAssertEqual(CardLayout.of(try item(kind: "prompt", title: String(repeating: "a", count: 180))), .standard)
    }

    func testLongPromptUsesPromptReadingCard() throws {
        XCTAssertEqual(CardLayout.of(try item(kind: "prompt", title: String(repeating: "a", count: 181))), .longPrompt)
        XCTAssertEqual(CardLayout.of(try item(kind: "prompt", title: String(repeating: "a", count: 666))), .longPrompt)
    }

    func testInlineListPromptThreshold() throws {
        XCTAssertTrue(CardLayout.isInlineListPrompt(try item(kind: "prompt", title: "be empirical")))
        XCTAssertTrue(CardLayout.isInlineListPrompt(try item(kind: "prompt", title: String(repeating: "a", count: 90))))
        XCTAssertFalse(CardLayout.isInlineListPrompt(try item(kind: "prompt", title: String(repeating: "a", count: 91))))
        XCTAssertFalse(CardLayout.isInlineListPrompt(try item(kind: "story", title: "short story")))
    }

    func testStoryHeadlineTiers() throws {
        XCTAssertEqual(CardLayout.of(try item(kind: "story", title: "OpenAI announced GPT-6.2 Cyber.")), .standard)
        XCTAssertEqual(CardLayout.of(try item(kind: "story", title: String(repeating: "a", count: 181))), .compactHeadline)
        XCTAssertEqual(CardLayout.of(try item(kind: "story", title: String(repeating: "a", count: 301))), .denseHeadline)
    }

    func testInnerScrollHandoffFlippedDocument() {
        // Document 0...600, viewport 300pt tall.
        // At top (0...300): can scroll down (deltaY < 0), cannot scroll up (deltaY > 0).
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: -8))
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: 8))

        // In the middle (150...450): can scroll either way.
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 150, visibleMaxY: 450, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: -8))
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 150, visibleMaxY: 450, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: 8))

        // At bottom (300...600): cannot scroll down (chains to next card), can scroll up.
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 300, visibleMaxY: 600, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: -8))
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 300, visibleMaxY: 600, documentMinY: 0, documentMaxY: 600, isFlipped: true, deltaY: 8))
    }

    func testInnerScrollHandoffNonFlippedDocument() {
        // Non-flipped (origin at bottom): top of document is 300...600, bottom is 0...300.
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 300, visibleMaxY: 600, documentMinY: 0, documentMaxY: 600, isFlipped: false, deltaY: -8))
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 300, visibleMaxY: 600, documentMinY: 0, documentMaxY: 600, isFlipped: false, deltaY: 8))
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 600, isFlipped: false, deltaY: -8))
        XCTAssertTrue(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 600, isFlipped: false, deltaY: 8))
    }

    func testInnerScrollHandoffWhenContentFits() {
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 280, isFlipped: true, deltaY: -8))
        XCTAssertFalse(InnerScrollHandoff.canScroll(visibleMinY: 0, visibleMaxY: 300, documentMinY: 0, documentMaxY: 300, isFlipped: true, deltaY: 8))
    }
}
