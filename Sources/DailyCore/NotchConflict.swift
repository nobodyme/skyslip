import Foundation

/// Pure check for whether another app already has a window occupying the
/// physical notch at the top-centre of a notched screen.
public enum NotchConflict {
    /// Snapshot of an on-screen window from `CGWindowListCopyWindowInfo`,
    /// in CoreGraphics top-left display coordinates.
    public struct Window: Equatable, Sendable {
        public var ownerPID: Int32
        public var ownerName: String
        public var layer: Int
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(ownerPID: Int32, ownerName: String, layer: Int, x: Double, y: Double, width: Double, height: Double) {
            self.ownerPID = ownerPID
            self.ownerName = ownerName
            self.layer = layer
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// The notched screen's bounds in CoreGraphics top-left display coordinates.
    public struct ScreenNotch: Equatable, Sendable {
        public var screenX: Double
        public var screenY: Double
        public var screenWidth: Double
        public var notchWidth: Double
        public var notchHeight: Double

        public init(screenX: Double, screenY: Double, screenWidth: Double, notchWidth: Double, notchHeight: Double) {
            self.screenX = screenX
            self.screenY = screenY
            self.screenWidth = screenWidth
            self.notchWidth = notchWidth
            self.notchHeight = notchHeight
        }
    }

    /// System processes that own menu bar / display chrome rather than third-party notch utilities.
    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "SystemUIServer",
        "Control Center",
        "ControlCenter",
        "Dock",
        "NotificationCenter",
        "Notification Center",
        "Spotlight",
    ]

    /// `kCGMainMenuWindowLevel` (`NSWindow.Level.mainMenu`).
    public static let mainMenuLayer = 24

    /// Returns the name of the first non-system app with a notch-sized window
    /// anchored at the top-centre of the notched screen, or `nil` if the notch is free.
    public static func competingOwner(
        in windows: [Window],
        notch: ScreenNotch,
        ignoringPID: Int32
    ) -> String? {
        guard notch.notchWidth > 0, notch.notchHeight > 0 else { return nil }
        let notchMidX = notch.screenX + notch.screenWidth / 2
        let maxNotchWindowWidth = notch.screenWidth * 0.7

        for w in windows {
            guard w.ownerPID != ignoringPID else { continue }
            guard !ignoredOwners.contains(w.ownerName) else { continue }
            guard w.layer >= mainMenuLayer else { continue }
            // Anchored at the top edge of the notched screen (a few points of slack).
            guard w.y >= notch.screenY - 4, w.y <= notch.screenY + 4 else { continue }
            // Wider than a single status item, narrower than a full-width menu bar backdrop.
            guard w.width >= 80, w.width < maxNotchWindowWidth else { continue }
            guard w.height >= 16, w.height <= 160 else { continue }
            // Spans the horizontal centre of the physical notch.
            guard w.x <= notchMidX, w.x + w.width >= notchMidX else { continue }
            return w.ownerName
        }
        return nil
    }
}
