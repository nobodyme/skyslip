import Foundation

/// Decides when a swipe may leave a long prompt for the next card, so reading
/// to the end of a prompt doesn't carry straight on into the next card.
///
/// Reading a long prompt is several swipes in a row, and the one that reaches
/// the end is followed by another before you've seen that it ended. So a swipe
/// that comes hard on the heels of the prompt scrolling bounces off its end
/// instead of moving the card: the rubber band shows it's the end. The swipe
/// after that bounce moves on, and so does any swipe once the prompt has been
/// still for `settle`.
///
/// A mouse wheel has no separate swipes, just turns: a wheel spun past the end
/// stops there, and the next turn after a pause moves on.
public struct PromptEdgeGuard: Sendable {
    /// How long the prompt has to be still before a swipe at its end moves the card.
    public static let settle: TimeInterval = 0.5

    private var lastScroll: TimeInterval = -.infinity
    private var bounced = false

    public init() {}

    /// Forgets the prompt (on another card, day or view).
    public mutating func reset() {
        lastScroll = -.infinity
        bounced = false
    }

    /// A swipe or turn that moves the prompt (it could still go that way).
    public mutating func scrolled(at time: TimeInterval) {
        lastScroll = time
        bounced = false
    }

    /// A later event of a swipe the prompt has: fingers still moving, coasting
    /// or bouncing at the end.
    public mutating func continued(at time: TimeInterval) {
        lastScroll = time
    }

    /// A new swipe or wheel turn heads for an end the prompt has already
    /// reached. True: move the card. False: the prompt keeps it and bounces.
    public mutating func mayLeave(at time: TimeInterval, isWheel: Bool) -> Bool {
        if time - lastScroll >= Self.settle || (bounced && !isWheel) {
            bounced = false
            return true
        }
        lastScroll = time
        if !isWheel { bounced = true }
        return false
    }
}
