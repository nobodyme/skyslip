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
    /// Every prompt, whatever its length, laid out like a story card: the gist is
    /// the headline, the prompt itself the body (sized by `PromptType`), then the
    /// @handle and links with a Copy icon at the row's end. A prompt longer than
    /// `PromptType.maxLines` stops there, under a fade, with "Show full prompt".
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

/// The size a prompt card sets its prompt at, by the prompt's length: a short
/// one is read at a glance, so it can be large; a long one steps down so more
/// of it fits before the cut. Matches the approved "Headline and body" mock.
public struct PromptType: Equatable, Sendable {
    /// The prompt's point size.
    public let size: Double
    /// Line height as a multiple of `size` (CSS `line-height`).
    public let lineHeight: Double

    public init(size: Double, lineHeight: Double) {
        self.size = size
        self.lineHeight = lineHeight
    }

    /// Lines of prompt shown on the card. Past this, the card shows the first
    /// lines under a fade and "Show full prompt" opens the rest in a sheet.
    public static let maxLines = 7

    /// Up to 140 characters: 19pt. Up to 300: 17pt. Longer: 15pt.
    public static func of(_ prompt: String) -> PromptType {
        switch prompt.count {
        case ...140: PromptType(size: 19, lineHeight: 1.4)
        case ...300: PromptType(size: 17, lineHeight: 1.45)
        default: PromptType(size: 15, lineHeight: 1.52)
        }
    }
}
