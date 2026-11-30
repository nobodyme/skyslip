import AppKit
import Combine
import Sparkle

/// Updates, through Sparkle. Once a day it fetches `appcast.xml` from the
/// latest GitHub Release (a few hundred bytes). When there's a newer version it
/// downloads it in the background, checks its EdDSA signature against
/// `SUPublicEDKey`, and installs it the next time the app quits (at logout or
/// restart, for an app that opens at login). Settings are in Support/Info.plist.
///
/// It never opens a window on its own: a scheduled check that has something to
/// show (an update it couldn't install by itself) turns the menu's
/// "Check for updates…" into "Update to X…" instead, so it stays quiet like
/// the rest of the app. Choosing either item shows Sparkle's own window.
@MainActor
final class Updates: NSObject, ObservableObject {
    /// The version waiting for the person, if a scheduled check found one.
    @Published private(set) var waiting: String?

    private var controller: SPUStandardUpdaterController?

    /// Only installed copies update themselves, so a dev build run from build/
    /// isn't replaced by the latest release. `DAILY_UPDATES=1` turns it on
    /// anyway, for testing.
    static var isEnabled: Bool {
        LoginItem.isInstalled || ProcessInfo.processInfo.environment["DAILY_UPDATES"] == "1"
    }

    override init() {
        super.init()
        guard Self.isEnabled, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    var isRunning: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

extension Updates: SPUUpdaterDelegate {
    /// `DAILY_UPDATE_FEED_URL` points a test copy at another appcast.
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["DAILY_UPDATE_FEED_URL"]
    }
}

extension Updates: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Never pop Sparkle's window from a scheduled check; the menu shows it instead.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { waiting = version }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { waiting = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { waiting = nil }
    }
}
