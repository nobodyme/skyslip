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

    private enum SwipeState: Equatable, Sendable {
        /// No active trackpad swipe.
        case idle
        /// Accumulating movement (or coasting from a quick flick) before the threshold.
        case tracking(distance: Double)
        /// This swipe already moved a card; ignore remaining movement and momentum.
        case moved
    }

    private var swipe: SwipeState = .idle
    private var lastWheelMove: TimeInterval = -.infinity

    public init() {}

    /// Clears any in-progress swipe or wheel cooldown (e.g. when leaving Cards).
    public mutating func reset() {
        swipe = .idle
        lastWheelMove = -.infinity
    }

    /// `deltaY` is the scroll's vertical movement: negative scrolls the content
    /// up, which brings the next card. `time` is when it arrived, in seconds (any steady clock).
    public mutating func handle(phase: Phase, deltaY: Double, time: TimeInterval) -> Move? {
        switch phase {
        case .wheel:
            guard deltaY != 0, time - lastWheelMove >= Self.wheelPause else { return nil }
            lastWheelMove = time
            return deltaY < 0 ? .next : .previous
        case .began:
            swipe = .tracking(distance: 0)
        case .changed, .ended, .momentum:
            break
        }
        guard case .tracking(let accumulated) = swipe else { return nil }
        let distance = accumulated + deltaY
        guard abs(distance) > Self.swipeDistance else {
            swipe = .tracking(distance: distance)
            return nil
        }
        swipe = .moved
        return distance < 0 ? .next : .previous
    }
}
