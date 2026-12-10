import Foundation

/// What a story or prompt carries when it's dragged out of the notch, in the
/// forms other apps read. Each app takes the richest one it understands:
///
/// - a story drops as a link. Finder makes a `.webloc` named after the
///   headline (`url` and `linkName`), Notes, Mail, Pages and Slack a link with the
///   headline as its text (`html`), and a plain-text editor or Terminal
///   "Headline — https://…" (`plainText`).
/// - a prompt drops as its text, without the quotes drawn round it or the
///   backticks that mark code, as the Copy button copies it. It has no link.
///
/// The gist isn't included: what drops is the thing that was picked up, the
/// same in every app, and a Slack message or a Finder file name has no room
/// for a paragraph.
public struct DragPayload: Equatable, Sendable {
    /// The headline, or the prompt, as plain text.
    public var title: String
    /// The X post, for a story. A prompt carries no link.
    public var url: URL?
    /// "Headline — https://…" for a story, the prompt itself for a prompt.
    public var plainText: String
    /// `<a href="…">Headline</a>` for a story.
    public var html: String?
    /// The headline without its closing full stop, for the name of the link:
    /// Finder adds ".webloc" to it, and "thirds..webloc" looks like a mistake.
    public var linkName: String {
        title.hasSuffix(".") && !title.hasSuffix("..") ? String(title.dropLast()) : title
    }

    public init(_ item: Feed.Item) {
        let title = Self.plain(item.title)
        self.title = title
        guard !item.isPrompt, item.url.isSafeHTTPS else {
            url = nil
            plainText = title
            html = nil
            return
        }
        url = item.url
        plainText = "\(title) — \(item.url.absoluteString)"
        html = "<a href=\"\(Self.escaped(item.url.absoluteString))\">\(Self.escaped(title))</a>"
    }

    /// `text` without the backticks that mark code.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "`", with: "")
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Whether a press on a card is a click, a drag through the cards, or a drag
/// out of the notch. Cards already drag up and down to change cards, so a drag
/// out starts either sideways, or by carrying a card down past the panel's edge.
/// A row in List doesn't page, so any drag past the threshold takes it out.
public enum DragIntent: Equatable, Sendable {
    /// Still within the click slop: letting go now is a click.
    case press
    /// Moving the card up or down to change cards.
    case page
    /// Taking the item out of the notch.
    case dragOut

    /// How far the pointer moves before a press becomes a drag, in points.
    public static let slop: Double = 6

    /// The intent for a pointer `dx`, `dy` points from where it was pressed.
    /// `current` is what the drag already is: once it's decided, sideways
    /// movement doesn't change it, only leaving the panel does.
    public static func of(dx: Double, dy: Double, isOutsidePanel: Bool, pages: Bool, current: DragIntent) -> DragIntent {
        switch current {
        case .dragOut:
            return .dragOut
        case .page:
            return isOutsidePanel ? .dragOut : .page
        case .press:
            if isOutsidePanel { return .dragOut }
            guard abs(dx) >= slop || abs(dy) >= slop else { return .press }
            return pages && abs(dy) >= abs(dx) ? .page : .dragOut
        }
    }
}
