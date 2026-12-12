import Foundation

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
