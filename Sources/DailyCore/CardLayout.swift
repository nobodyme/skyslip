import Foundation

/// How a card in Cards view lays out its text, shared across the Mac app (and
/// mirrored by the blog's `DailyDay.astro` thresholds).
public enum CardLayout: Equatable, Sendable {
    /// Standard story poster: a 21pt headline over a 16pt gist.
    case standard
    /// Slightly tighter headline for unusually long story headlines (181–300 chars).
    case compactHeadline
    /// Dense headline fallback for extreme story headlines (> 300 chars) so header
    /// and footer never clip off the card.
    case denseHeadline
    /// Every prompt, whatever its length: the Prompt Reading Card. The gist leads;
    /// the prompt sits in a subtle inset surface with a Copy icon in its corner,
    /// scrolling if it overflows; the @handle and links follow below, as on a story.
    case prompt

    /// Character threshold above which a story headline tightens.
    public static let longThreshold = 180
    /// Character threshold above which a non-prompt story headline switches to dense mode.
    public static let denseHeadlineThreshold = 300
    /// Character threshold at or below which a prompt in List view sits on one
    /// horizontal row with the Copy prompt pill on the right. It was 90 when
    /// List set prompts at 13.5pt, and is scaled to its 15pt (90 × 13.5 / 15).
    public static let inlineListPromptThreshold = 80

    /// True when a List prompt is short enough to keep its Copy prompt pill on the
    /// same row instead of dropping it to the bottom-right below multi-line text.
    public static func isInlineListPrompt(_ item: Feed.Item) -> Bool {
        item.isPrompt && item.title.count <= inlineListPromptThreshold
    }

    public static func of(_ item: Feed.Item) -> CardLayout {
        if item.isPrompt { return .prompt }
        let length = item.title.count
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
