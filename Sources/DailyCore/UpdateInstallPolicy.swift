import Foundation

/// Decides when a downloaded update can silently swap the bundle and relaunch
/// the app without interrupting whoever is at the Mac.
public enum UpdateInstallPolicy {
    /// Quiet period without mouse or keyboard input before relaunching on an
    /// unlocked screen. Matches the morning-peek presence window.
    public static let idleThreshold: TimeInterval = 5 * 60
    /// How long to wait before re-checking when the panel or another window is open.
    public static let busyRecheckDelay: TimeInterval = 60

    public enum Action: Equatable {
        /// Safe to install and relaunch right now.
        case installNow
        /// Wait this many seconds, then check again.
        case wait(TimeInterval)
    }

    public static func evaluate(
        isPanelBusy: Bool,
        hasOtherWindows: Bool,
        isScreenLocked: Bool,
        idleSeconds: TimeInterval,
        idleThreshold: TimeInterval = Self.idleThreshold
    ) -> Action {
        guard !isPanelBusy, !hasOtherWindows else {
            return .wait(min(busyRecheckDelay, max(idleThreshold, 1)))
        }
        if isScreenLocked || idleSeconds >= idleThreshold {
            return .installNow
        }
        let remaining = idleThreshold - max(idleSeconds, 0)
        return .wait(max(remaining, 1))
    }
}
