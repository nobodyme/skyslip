import Foundation

/// Which of ↑ and ↓ brings the next card in Cards. The next card always rises
/// from below; this only picks the key. Chosen with "Natural arrow keys" in
/// the right-click menu.
public enum CardArrowKeys: String, CaseIterable, Sendable {
    /// ↑ for the next card, ↓ for the previous one: the arrow points the way
    /// the card moves, like pushing a phone feed up with a finger. The default,
    /// and the blog's keys. In List, ↑ brings the next item up the same way
    /// (`ListKeyScroll`).
    case upForNext
    /// ↓ for the next card, ↑ for the previous one: the arrow points the way
    /// you travel through the day, like ↓ in a list.
    case downForNext

    public enum Arrow: Sendable { case up, down }

    /// The card move an arrow key makes.
    public func move(for arrow: Arrow) -> ScrollPager.Move {
        switch (self, arrow) {
        case (.downForNext, .down), (.upForNext, .up): return .next
        case (.downForNext, .up), (.upForNext, .down): return .previous
        }
    }

    /// The other mapping, for the menu's toggle.
    public var swapped: CardArrowKeys { self == .downForNext ? .upForNext : .downForNext }
}

extension CardArrowKeys {
    /// The right-click menu's toggle, worded like the Mac's "Natural scrolling":
    /// it names the default, `upForNext`, and is ticked while that's on.
    /// Unticked, ↓ brings the next card.
    public static let menuTitle = "Natural arrow keys"
    /// The line under the title, on macOS 14.4 and later, where menus have one.
    public static let menuSubtitle = "↑ brings the next card"
}
