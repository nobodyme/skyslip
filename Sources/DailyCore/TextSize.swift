import Foundation

/// How big List's text is set: its stories, prompts and day heading, and the
/// top story in the morning peek, which is shown as List shows it. Large is
/// the size the app has always used, the blog's own sizes; Medium and Small
/// are two steps down for people who'd rather see more of the day at once.
/// Chosen from "List Text Size" in the right-click menu, or ⌘+ and ⌘− while
/// List is open, as in Mail, Messages and News.
///
/// Only List's reading text changes. The labels, buttons and day links around
/// it stay as they are, and so does the panel: smaller text gets more room,
/// not a smaller window. Cards keep one size for everyone.
public enum TextSize: String, CaseIterable, Sendable {
    case small, medium, large

    /// Large: what the app has always shown, so nobody's text moves.
    public static let `default` = TextSize.large

    /// How much smaller than Large: about 1.5pt a step on List's 16pt text
    /// (16, 14.5, 13), 3pt on its 30pt day heading (30, 27, 24).
    public var scale: Double {
        switch self {
        case .large: 1
        case .medium: 0.9
        case .small: 0.8
        }
    }

    /// Text no smaller than this, whatever the step: the size of the labels
    /// around it. (Text already smaller than it, at Large, keeps its size.)
    public static let minimumPoints: Double = 12

    /// The point size for text that is `large` points at Large, to the half
    /// point, and never under `minimumPoints`.
    public func points(_ large: Double) -> Double {
        guard self != .large else { return large }
        return max(min(large, Self.minimumPoints), Self.halfPoints(large * scale))
    }

    /// A gap, line spacing or offset that goes with the text, scaled the same
    /// way, to the half point, with no minimum.
    public func spacing(_ large: Double) -> Double {
        self == .large ? large : Self.halfPoints(large * scale)
    }

    private static func halfPoints(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    /// One step bigger (⌘+), or nil at Large.
    public var bigger: TextSize? {
        switch self {
        case .small: .medium
        case .medium: .large
        case .large: nil
        }
    }

    /// One step smaller (⌘−), or nil at Small.
    public var smaller: TextSize? {
        switch self {
        case .large: .medium
        case .medium: .small
        case .small: nil
        }
    }

    /// With ⌘ held: +1 for ⌘+ (or ⌘=, the same key on a US keyboard), −1 for
    /// ⌘−, on the main keys or the keypad; nil for any other key. Read from the
    /// character the key types, so it follows the keyboard layout: on a German
    /// one + has a key of its own, and the key where US has = types ´. Layouts
    /// with other alphabets (Cyrillic, Greek) still type = and - there.
    public static func shortcutStep(keyCode: UInt16, characters: String?) -> Int? {
        switch characters {
        case "+", "=": return 1
        case "-": return -1
        default: break
        }
        switch keyCode {
        case 69: return 1 // keypad +
        case 78: return -1 // keypad −
        default: return nil
        }
    }

    /// The right-click menu's submenu. Named for List, as Cards keep their size.
    public static let menuTitle = "List Text Size"

    /// The choices, biggest first, as they're listed in the menu.
    public static let menuOrder: [TextSize] = [.large, .medium, .small]

    /// The choice's name in the menu.
    public var title: String {
        switch self {
        case .large: "Large"
        case .medium: "Medium"
        case .small: "Small"
        }
    }
}
