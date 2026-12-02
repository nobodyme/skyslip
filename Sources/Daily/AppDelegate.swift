import AppKit
import DailyCore

/// Wires the app together and decides when to check the feed: at launch, when
/// the Mac wakes or is unlocked, and every 30 minutes. The feed changes once a
/// day, so that's plenty, and an unchanged feed is an empty 304.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: NotchModel!
    private var controller: NotchController!
    private var timer: Timer?
    private var scheduledRefresh: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let preferences = Preferences()
        let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Daily", isDirectory: true)
        let client = FeedClient(url: preferences.feedURL, preferences: preferences, cacheDirectory: cache)

        model = NotchModel(preferences: preferences, client: client)
        controller = NotchController(model: model)

        // A background app people forget they installed is the point: start it at
        // login from the first launch once installed. "Open at login" in the
        // notch's menu turns it off. Dev builds run from build/ are left alone.
        if LoginItem.isInstalled, preferences.isFirstLaunch() { LoginItem.setEnabled(true) }

        if let cached = client.cached() { model.show(cached) }
        refresh(after: 0)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            // Give the network a few seconds to come back after wake.
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(after: 5) }
            })
        }
        // A pop held back while a full-screen app was in front goes out on return.
        observers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.popIfDue() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.reposition() }
        })

        let timer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(after: 0) }
        }
        timer.tolerance = 5 * 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh(after seconds: Double) {
        // Coalesce bursts (e.g. wake + screen wake + session active) into one check.
        scheduledRefresh?.cancel()
        scheduledRefresh = Task { [weak self, model] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            self?.scheduledRefresh = nil
            await model?.refresh()
        }
    }
}
