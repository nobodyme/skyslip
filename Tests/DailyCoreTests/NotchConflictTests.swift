import Foundation
import Testing
@testable import DailyCore

struct NotchConflictTests {
    private let screen = NotchConflict.ScreenNotch(
        screenX: 0,
        screenY: 0,
        screenWidth: 1470,
        notchWidth: 185,
        notchHeight: 32
    )

    @Test func detectsCompetingNotchApp() {
        let windows = [
            NotchConflict.Window(ownerPID: 500, ownerName: "Alcove", layer: 27, x: 560, y: 0, width: 350, height: 32),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: screen, ignoringPID: 100) == "Alcove")
    }

    @Test func ignoresOwnPID() {
        let windows = [
            NotchConflict.Window(ownerPID: 100, ownerName: "SkySlip", layer: 27, x: 561, y: 0, width: 347, height: 32),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: screen, ignoringPID: 100) == nil)
    }

    @Test func ignoresSystemProcessesAndFullWidthBars() {
        let windows = [
            NotchConflict.Window(ownerPID: 1, ownerName: "Window Server", layer: 24, x: 0, y: 0, width: 1470, height: 37),
            NotchConflict.Window(ownerPID: 2, ownerName: "Control Center", layer: 25, x: 600, y: 0, width: 280, height: 32),
            NotchConflict.Window(ownerPID: 3, ownerName: "SystemUIServer", layer: 25, x: 600, y: 0, width: 280, height: 32),
            // Full-width browser menu bar backdrop (like Brave in full-screen)
            NotchConflict.Window(ownerPID: 4, ownerName: "Brave Browser", layer: 26, x: 0, y: 0, width: 1470, height: 37),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: screen, ignoringPID: 100) == nil)
    }

    @Test func ignoresNormalWindowsStatusItemsAndOffCenterBars() {
        let windows = [
            // Normal window layer
            NotchConflict.Window(ownerPID: 10, ownerName: "Safari", layer: 0, x: 500, y: 0, width: 400, height: 32),
            // Below the top edge (e.g. toast / HUD)
            NotchConflict.Window(ownerPID: 11, ownerName: "Brave Browser", layer: 999, x: 551, y: 45, width: 368, height: 50),
            // Single status bar item (too narrow)
            NotchConflict.Window(ownerPID: 12, ownerName: "Stats", layer: 25, x: 720, y: 0, width: 48, height: 24),
            // Off to the right of the notch
            NotchConflict.Window(ownerPID: 13, ownerName: "Bartender", layer: 25, x: 1100, y: 0, width: 240, height: 32),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: screen, ignoringPID: 100) == nil)
    }

    @Test func returnsNilWithoutPhysicalNotch() {
        let external = NotchConflict.ScreenNotch(
            screenX: 0,
            screenY: 0,
            screenWidth: 1920,
            notchWidth: 0,
            notchHeight: 24
        )
        let windows = [
            NotchConflict.Window(ownerPID: 500, ownerName: "NotchNook", layer: 27, x: 800, y: 0, width: 320, height: 24),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: external, ignoringPID: 100) == nil)
    }

    @Test func detectsCompetingAppOnSecondaryOffsetScreen() {
        let secondary = NotchConflict.ScreenNotch(
            screenX: 1920,
            screenY: 200,
            screenWidth: 1512,
            notchWidth: 185,
            notchHeight: 38
        )
        let windows = [
            NotchConflict.Window(ownerPID: 600, ownerName: "boringNotch", layer: 27, x: 2500, y: 200, width: 350, height: 38),
        ]
        #expect(NotchConflict.competingOwner(in: windows, notch: secondary, ignoringPID: 100) == "boringNotch")
    }

    @Test func placementPreferencePersists() {
        let suite = "NotchConflictTests.placement.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = Preferences(defaults: defaults)
        #expect(prefs.placement == nil)

        prefs.placement = .menuBar
        #expect(prefs.placement == .menuBar)

        prefs.placement = .notch
        #expect(prefs.placement == .notch)

        prefs.placement = nil
        #expect(prefs.placement == nil)
    }
}
