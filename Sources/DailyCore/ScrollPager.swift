import Foundation

/// Turns scroll events in Cards into card moves: one card per swipe, like the
/// blog's snapping feed.
///
/// A trackpad (or Magic Mouse) swipe is one gesture: it begins, changes while
/// the fingers move, ends when they lift, and then momentum keeps sending
/// events for a second or more. However long or hard the swipe, it moves one
/// card. Momentum counts only for a quick flick that hadn't moved a card
/// before the fingers lifted.
///
/// A mouse wheel has no gestures: each turn moves one card, a short pause
/// apart, so spinning it doesn't fly through the day.
public struct ScrollPager: Sendable {
    public enum Move: Equatable, Sendable { case next, previous }

    public enum Phase: Equatable, Sendable {
        /// The fingers touched down: a new swipe.
        case began
        /// The fingers are moving.
        case changed
        /// The fingers lifted, or the swipe was cancelled.
        case ended
        /// Coasting after the fingers lifted.
        case momentum
        /// A mouse wheel, which has no phases.
        case wheel
    }

    /// How far a swipe goes before it moves a card, in points.
    public static let swipeDistance: Double = 28
    /// The pause between wheel moves, in seconds.
    public static let wheelPause: TimeInterval = 0.3

    private var distance: Double = 0
    private var movedThisSwipe = false
    private var lastWheelMove: TimeInterval = -.infinity

    public init() {}

    /// `deltaY` is the scroll's vertical movement: negative scrolls the content
    /// up, which brings the next card. `time` is when it arrived, in seconds (any steady clock).
    public mutating func handle(phase: Phase, deltaY: Double, time: TimeInterval) -> Move? {
        switch phase {
        case .wheel:
            guard deltaY != 0, time - lastWheelMove >= Self.wheelPause else { return nil }
            lastWheelMove = time
            return deltaY < 0 ? .next : .previous
        case .began:
            distance = 0
            movedThisSwipe = false
        case .changed, .ended, .momentum:
            break
        }
        guard !movedThisSwipe else { return nil }
        distance += deltaY
        guard abs(distance) > Self.swipeDistance else { return nil }
        movedThisSwipe = true
        return distance < 0 ? .next : .previous
    }
}
