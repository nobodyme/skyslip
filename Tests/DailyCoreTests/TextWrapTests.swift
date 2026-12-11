import CoreText
import DailyCore
import XCTest

final class TextWrapTests: XCTestCase {
    private let width = 380.0
    private let headline = "Cloudflare open-sourced a new version of its security-audit skill, which now works more like a full audit harness than a prompt."
    private let gists = [
        "A model classifier, tested on a year of incidents and reverts, sorts risky changes; by November 96% merged with one human or fewer, a third with none.",
        "Scripts split the code, read-only reviewers check each unit and a separate checker re-verifies every finding; a full audit costs about $15 to $100 per service.",
        "Agents can now run `git bisect` on their own: give them the failing test and a known good commit, and they come back with the change that broke it.",
    ]

    private func font(_ size: Double, bold: Bool = false) -> CTFont {
        let regular = CTFontCreateUIFontForLanguage(.system, size, nil)!
        return bold ? CTFontCreateCopyWithSymbolicTraits(regular, size, nil, .boldTrait, .boldTrait)! : regular
    }

    private func wrap(_ text: String, size: Double, bold: Bool = false) -> TextWrap {
        TextWrap(text, font: font(size, bold: bold), code: CTFontCreateUIFontForLanguage(.userFixedPitch, size - 1, nil)!)
    }

    func testCodeSpans() {
        XCTAssertEqual(CodeSpans.split("run `ls` now").map(\.isCode), [false, true, false])
        XCTAssertEqual(CodeSpans.split("run `ls` now").map(\.text), ["run ", "ls", " now"])
        XCTAssertEqual(CodeSpans.split("a trailing `tick").map(\.text), ["a trailing ", "`tick"])
        XCTAssertEqual(CodeSpans.split("a trailing `tick").map(\.isCode), [false, false])
    }

    func testBalancedHeadlineKeepsItsLinesAndNarrows() {
        let text = wrap(headline, size: 21, bold: true)
        let lines = text.layout(width: width).lines
        XCTAssertGreaterThan(lines, 1)
        let balanced = text.balancedWidth(maxWidth: width)
        XCTAssertLessThan(balanced, width)
        XCTAssertEqual(text.layout(width: balanced).lines, lines)
        // Any narrower and it takes another line: it's the narrowest that fits.
        XCTAssertGreaterThan(text.layout(width: balanced - 4).lines, lines)
    }

    func testOneLineIsNotBalanced() {
        XCTAssertEqual(wrap("A short headline.", size: 21, bold: true).balancedWidth(maxWidth: width), width)
    }

    func testPrettyGistNeverEndsOnOneWord() {
        var fixed = 0
        for gist in gists {
            for size in stride(from: 14.0, through: 17.0, by: 0.5) {
                let text = wrap(gist, size: size)
                let full = text.layout(width: width)
                let pretty = text.prettyWidth(maxWidth: width)
                let after = text.layout(width: pretty)
                if full.lastLineWords >= 2 {
                    XCTAssertEqual(pretty, width, "left alone when it already ends well")
                    continue
                }
                fixed += 1
                XCTAssertGreaterThanOrEqual(after.lastLineWords, 2, "\(size)pt: \(gist)")
                XCTAssertLessThanOrEqual(after.lines, full.lines + 1, "at most one extra line: \(size)pt")
            }
        }
        XCTAssertGreaterThan(fixed, 0, "no gist ended on a lone word, so nothing was tested")
    }

    func testPrettyMatchesTheFontsOwnKerning() {
        // At 16pt and 380pt this ends on "service." alone; 361pt moves "per" down
        // beside it, in four lines. Measuring without pair kerning missed it.
        let text = wrap(gists[1], size: 16)
        XCTAssertEqual(text.layout(width: width).lastLineWords, 1)
        let pretty = text.prettyWidth(maxWidth: width)
        XCTAssertLessThan(pretty, width)
        XCTAssertEqual(text.layout(width: pretty).lines, text.layout(width: width).lines)
    }

    func testLinesShownEndsTheCutOnWords() {
        let font = CTFontCreateWithName("Helvetica" as CFString, 15, nil)
        let wrap = TextWrap("one\ntwo\nthree\n\nfour\nfive", font: font, code: font)
        XCTAssertEqual(wrap.linesShown(limit: 3, width: 300), 3)
        // The 4th line is the blank one between paragraphs: stop at "three".
        XCTAssertEqual(wrap.linesShown(limit: 4, width: 300), 3)
        XCTAssertEqual(wrap.linesShown(limit: 5, width: 300), 5)
        XCTAssertEqual(wrap.linesShown(limit: 9, width: 300), 6)
    }

    func testTextRunsFindWhereTheLastCharacterLands() throws {
        let runs = TextRuns([(headline, font(16, bold: true), 0), ("  @someone\u{00A0}M", font(14), 0)])
        let length = (headline + "  @someone\u{00A0}M" as NSString).length
        let place = try XCTUnwrap(runs.place(ofCharacterAt: length - 1, width: width))
        XCTAssertEqual(place.line, place.lines - 1, "the last character is on the last line")
        XCTAssertGreaterThan(place.lines, 1)
        XCTAssertGreaterThan(place.maxX, place.minX)
        XCTAssertLessThanOrEqual(place.maxX, width)
        XCTAssertNil(runs.place(ofCharacterAt: length, width: width), "past the end")
    }
}
