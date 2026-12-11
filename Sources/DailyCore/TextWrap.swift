import CoreText
import Foundation

/// Text with `backticks` shown as code, the one formatting Daily allows.
public enum CodeSpans {
    /// The text cut into runs of plain text and code. An unmatched trailing
    /// backtick is kept literally, in a plain run.
    public static func split(_ text: String) -> [(text: String, isCode: Bool)] {
        let parts = text.split(separator: "`", omittingEmptySubsequences: false)
        let hasUnmatched = parts.count.isMultiple(of: 2)
        return parts.enumerated().map { index, part in
            let isTrailingUnmatched = hasUnmatched && index == parts.count - 1
            return (isTrailingUnmatched ? "`" + part : String(part), !isTrailingUnmatched && index % 2 == 1)
        }
    }
}

/// How wide to set a card's text so its lines read evenly, as the blog's Cards
/// do with CSS `text-wrap`. SwiftUI on macOS 14 has no such option, so the text
/// is laid out with Core Text at a few widths and the view is given the width
/// that wraps best.
public struct TextWrap {
    private let setter: CTFramesetter
    private let string: NSString

    /// `font` and `code` are the fonts the view draws plain and `code` runs in;
    /// `kerning` is the view's `.kerning`, in points.
    public init(_ text: String, font: CTFont, code: CTFont, kerning: Double = 0) {
        let out = NSMutableAttributedString()
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        let kernKey = NSAttributedString.Key(kCTKernAttributeName as String)
        for run in CodeSpans.split(text) {
            var attributes: [NSAttributedString.Key: Any] = [fontKey: run.isCode ? code : font]
            // A kern of 0 turns the font's own pair kerning off, so set it only
            // when there is tracking to add, as SwiftUI's `.kerning` does.
            if kerning != 0 { attributes[kernKey] = kerning }
            out.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        string = out.string as NSString
        setter = CTFramesetterCreateWithAttributedString(out)
    }

    /// The number of lines at `width`, and how many words the last one holds.
    public func layout(width: Double) -> (lines: Int, lastLineWords: Int) {
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 100_000), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine], let last = lines.last else { return (0, 0) }
        let range = CTLineGetStringRange(last)
        let tail = string.substring(with: NSRange(location: range.location, length: range.length))
        return (lines.count, tail.split(whereSeparator: \.isWhitespace).count)
    }

    /// How many lines to show when the text is cut at `limit` lines at `width`:
    /// `limit`, less any blank lines (paragraph breaks) the cut would end on, so
    /// the fade over the last line shown falls on words. All of them if it fits.
    public func linesShown(limit: Int, width: Double) -> Int {
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 100_000), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine] else { return 0 }
        var shown = min(limit, lines.count)
        while shown > 1 {
            let range = CTLineGetStringRange(lines[shown - 1])
            let line = string.substring(with: NSRange(location: range.location, length: range.length))
            guard line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { break }
            shown -= 1
        }
        return shown
    }

    /// `text-wrap: balance`, for headlines: the narrowest width that keeps the
    /// text on as many lines as it takes at `maxWidth`, so the lines come out
    /// close in length instead of a full line over a short one.
    public func balancedWidth(maxWidth: Double) -> Double {
        let lines = layout(width: maxWidth).lines
        guard lines > 1 else { return maxWidth }
        var tooNarrow = maxWidth / 2, wideEnough = maxWidth
        for _ in 0..<10 {
            let mid = (tooNarrow + wideEnough) / 2
            if layout(width: mid).lines > lines { tooNarrow = mid } else { wideEnough = mid }
        }
        // A little slack, so SwiftUI's own layout doesn't wrap one line sooner.
        return min(maxWidth, wideEnough + 2)
    }

    /// `text-wrap: pretty`, for paragraphs: `maxWidth`, unless the last line
    /// would hold a single word. Then the widest width a little narrower that
    /// moves a second word down beside it: one that keeps the line count if
    /// there is one, otherwise one that takes a single extra line (a card has
    /// room for it). `maxWidth` if neither exists.
    public func prettyWidth(maxWidth: Double) -> Double {
        let full = layout(width: maxWidth)
        guard full.lines > 1, full.lastLineWords < 2 else { return maxWidth }
        var extraLine: Double?
        var width = maxWidth - 1
        while width >= maxWidth * 0.8 {
            let narrower = layout(width: width)
            if narrower.lines > full.lines + 1 { break }
            if narrower.lastLineWords >= 2 {
                if narrower.lines == full.lines { return width }
                if extraLine == nil { extraLine = width }
            }
            width -= 1
        }
        return extraLine ?? maxWidth
    }
}

/// Text in runs of different fonts, laid out with Core Text as SwiftUI lays out
/// a `Text`, to find where one character lands: SwiftUI can't say where a run
/// inside a `Text` is drawn, and List puts a Copy button over the end of one.
public struct TextRuns {
    private let setter: CTFramesetter

    /// Each run's text, font and tracking in points (0 for none, as `TextWrap`).
    public init(_ runs: [(text: String, font: CTFont, kerning: Double)]) {
        let out = NSMutableAttributedString()
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        let kernKey = NSAttributedString.Key(kCTKernAttributeName as String)
        for run in runs {
            var attributes: [NSAttributedString.Key: Any] = [fontKey: run.font]
            if run.kerning != 0 { attributes[kernKey] = run.kerning }
            out.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        setter = CTFramesetterCreateWithAttributedString(out)
    }

    /// Where the character at UTF-16 offset `index` sits at `width`: the line
    /// it's on (from 0), how many lines there are, and its left and right edges.
    public func place(ofCharacterAt index: Int, width: Double) -> (line: Int, lines: Int, minX: Double, maxX: Double)? {
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 100_000), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine] else { return nil }
        for (number, line) in lines.enumerated() {
            let range = CTLineGetStringRange(line)
            guard index >= range.location, index < range.location + range.length else { continue }
            let minX = CTLineGetOffsetForStringIndex(line, index, nil)
            let maxX = CTLineGetOffsetForStringIndex(line, index + 1, nil)
            return (number, lines.count, Double(minX), Double(maxX))
        }
        return nil
    }
}
