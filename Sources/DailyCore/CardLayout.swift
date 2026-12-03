import Foundation

/// How a card in Cards view lays out its text, shared across the Mac app (and
/// mirrored by the blog's `DailyDay.astro` thresholds).
public enum CardLayout: Equatable, Sendable {
    /// Standard poster: balanced editorial hierarchy (1.45× title-to-gist ratio).
    case standard
    /// Slightly tighter headline for unusually long story headlines (181–300 chars).
    case compactHeadline
    /// Dense headline fallback for extreme story headlines (> 300 chars) so header
    /// and footer never clip off the card.
    case denseHeadline
    /// Long prompt (> 180 chars): gist leads as the summary, full prompt sits in a
    /// subtle inset surface (scrolling cleanly if it overflows), and Copy becomes a pill.
    case longPrompt

    /// Character threshold above which a prompt switches from a bold quote poster
    /// to the Prompt Reading Card (and above which story headlines tighten).
    public static let longThreshold = 180
    /// Character threshold above which a non-prompt story headline switches to dense mode.
    public static let denseHeadlineThreshold = 300

    public static func of(_ item: Feed.Item) -> CardLayout {
        let length = item.title.count
        if item.isPrompt {
            return length > longThreshold ? .longPrompt : .standard
        }
        if length > denseHeadlineThreshold { return .denseHeadline }
        if length > longThreshold { return .compactHeadline }
        return .standard
    }
}

/// Decides whether a vertical scroll event over an inner scrollable prompt box
/// should be handled by that scroll view instead of paging to another card.
public enum InnerScrollHandoff {
    /// Tolerance in points before considering a scroll view at its top or bottom edge.
    public static let edgeTolerance: Double = 1

    /// True when the scroll view's document is taller than its visible viewport and
    /// can move further in the direction of `deltaY` (negative `deltaY` scrolls
    /// content up to reveal text further down; positive reveals text further up).
    public static func canScroll(
        visibleMinY: Double,
        visibleMaxY: Double,
        documentMinY: Double,
        documentMaxY: Double,
        isFlipped: Bool,
        deltaY: Double
    ) -> Bool {
        let viewport = visibleMaxY - visibleMinY
        let document = documentMaxY - documentMinY
        guard document > viewport + edgeTolerance, deltaY != 0 else { return false }

        let readingDown = deltaY < 0
        if isFlipped {
            return readingDown
                ? visibleMaxY < documentMaxY - edgeTolerance
                : visibleMinY > documentMinY + edgeTolerance
        } else {
            return readingDown
                ? visibleMinY > documentMinY + edgeTolerance
                : visibleMaxY < documentMaxY - edgeTolerance
        }
    }
}
