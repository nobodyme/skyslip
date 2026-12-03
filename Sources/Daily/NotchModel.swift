import AppKit
import DailyCore

/// The notch's size and position on its screen. A Mac without a notch (an
/// external display, an older MacBook) gets the same pill, centred under the
/// top edge.
struct NotchGeometry: Equatable {
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var hasNotch: Bool { notchWidth > 0 }

    static let preview = NotchGeometry(notchWidth: 185, notchHeight: 32)

    static func of(_ screen: NSScreen) -> NotchGeometry {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return NotchGeometry(notchWidth: screen.frame.width - left.width - right.width, notchHeight: top)
        }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return NotchGeometry(notchWidth: 0, notchHeight: max(menuBar, 24))
    }
}

/// What the notch shows and why. All state changes go through `state`, while
/// this class runs its side effects (preferences, timers, network, URLs).
@MainActor
final class NotchModel: ObservableObject {
    typealias Mode = NotchMode

    @Published private(set) var state: NotchState
    @Published var viewMode: ViewMode {
        didSet { preferences.viewMode = viewMode }
    }
    /// The prompt just copied, for 2 seconds, so its button can say so.
    @Published private(set) var copiedPrompt: String?
    @Published var geometry: NotchGeometry = .preview
    /// Bumped to rebuild the views from scratch (see NotchController's occlusion handling).
    @Published var renderToken = 0

    /// Whether the notch can be seen right now. False in a full-screen app's
    /// space, where a pop would go unseen, so it waits until they're back.
    var canPop: () -> Bool = { true }

    /// Whether the pointer is over the panel right now. The peek stays while
    /// it's being read. Set by NotchController from the real pointer position.
    var isPointerOverPanel: () -> Bool = { false }

    /// Called after every feed check, whatever started it and however it went,
    /// so AppDelegate can set the next timed check.
    var didRefresh: () -> Void = {}

    /// The time, for the peek hours. `scripts/debug.sh clock:<ISO 8601>` sets it.
    var now: () -> Date = Date.init

    private let preferences: Preferences
    private let client: FeedClient?
    private var peekTimer: Task<Void, Never>?
    private var morningTimer: Task<Void, Never>?
    private var copiedTimer: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?

    init(preferences: Preferences, client: FeedClient?) {
        self.preferences = preferences
        self.client = client
        self.viewMode = preferences.viewMode
        self.state = NotchState(lastSeenDate: preferences.lastSeenDate, lastPeekedDate: preferences.lastPeekedDate)
    }

    var mode: Mode { state.mode }
    var feed: Feed? { state.feed }
    var dayIndex: Int { state.dayIndex }
    var cardIndex: Int { state.cardIndex }
    var cardStep: Int { state.cardStep }
    var isUnread: Bool { state.isUnread }
    var day: Feed.Day? { state.day }
    var cards: [Card] { state.cards }

    // MARK: Feed

    /// - Parameter asked: true for *Check for news now*. Someone who asked gets
    ///   the peek whatever the hour.
    func refresh(asked: Bool = false) async {
        // Deduplicate overlapping triggers (wake burst, timer, manual refresh).
        if let refreshTask {
            await refreshTask.value
            if asked { popIfDue(asked: true) }
            return
        }
        guard let client else { return }
        let task = Task { @MainActor [weak self] in
            defer { self?.refreshTask = nil }
            do {
                let result = try await client.fetch()
                guard let self else { return }
                self.preferences.noteNewestDay(result.feed.latest.date, at: Date())
                DebugHooks.log("feed \(result.changed ? "changed" : "unchanged (304)"), newest day \(result.feed.latest.date)")
                if result.changed || self.feed == nil { self.show(result.feed, asked: asked) } else { self.popIfDue(asked: asked) }
            } catch {
                NSLog("couldn't fetch the feed: \(error)")
                DebugHooks.log("feed check failed: \(error)")
                // Offline on wake: a peek held for the morning still goes out.
                self?.popIfDue(asked: asked)
            }
        }
        refreshTask = task
        await task.value
        // Once per check, after it's done, however it went: AppDelegate sets the next timed check.
        didRefresh()
    }

    func show(_ new: Feed, asked: Bool = false) {
        mutate { $0.receive(new, canPop: self.canPop(), inPeekHours: asked || PopPolicy.isPeekHour(self.now())) }
    }

    /// Pops for a new day (once), or shows the pill while the day is unread.
    /// A day that lands outside the peek hours shows the pill and peeks in the
    /// person's morning (see `PopPolicy.peekHours`).
    func popIfDue(asked: Bool = false) {
        mutate { $0.popIfDue(canPop: self.canPop(), inPeekHours: asked || PopPolicy.isPeekHour(self.now())) }
    }

    // MARK: What people do

    func expand() {
        mutate { $0.expand() }
    }

    func hideForToday() {
        clearCopiedPrompt()
        mutate { $0.hideForToday() }
    }

    func collapse() {
        clearCopiedPrompt()
        mutate { $0.collapse() }
    }

    func hoverNotch() {
        mutate { $0.hoverNotch() }
    }

    func leavePill() {
        mutate { $0.leavePill() }
    }

    func leavePeek() {
        mutate { $0.leavePeek() }
    }

    func open(_ url: URL) {
        clearCopiedPrompt()
        mutate { $0.open(url) }
    }

    /// True if there was a card to move to.
    @discardableResult func nextCard() -> Bool { state.moveCard(by: 1) }
    @discardableResult func previousCard() -> Bool { state.moveCard(by: -1) }

    /// "‹ Sat": the day before, in the notch, or on the blog past the oldest one here.
    func showOlderDay() {
        clearCopiedPrompt()
        mutate { $0.showOlderDay() }
    }

    /// "Mon ›"
    func showNewerDay() {
        clearCopiedPrompt()
        state.showNewerDay()
    }

    func showToday() {
        clearCopiedPrompt()
        state.showToday()
    }

    /// Copies a prompt's exact text, without the quotes drawn round it or the
    /// backticks that mark code, as the blog's Copy button does.
    func copyPrompt(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text.replacingOccurrences(of: "`", with: ""), forType: .string)
        copiedPrompt = text
        copiedTimer?.cancel()
        copiedTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            self.copiedPrompt = nil
            self.copiedTimer = nil
        }
    }

    /// List's Copy prompt is a link in the item's paragraph, so it carries the
    /// prompt in a URL of its own that `follow(_:)` copies instead of opening.
    static func copyURL(for prompt: String) -> URL {
        var components = URLComponents()
        components.scheme = copyScheme
        components.host = "copy"
        components.queryItems = [URLQueryItem(name: "prompt", value: prompt)]
        return components.url!
    }

    private static let copyScheme = "daily-prompt"

    /// A link in the panel: a prompt's Copy link copies it, anything else opens.
    func follow(_ url: URL) {
        if url.scheme == Self.copyScheme {
            if let prompt = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "prompt" })?.value {
                copyPrompt(prompt)
            }
            return
        }
        open(url)
    }

    // MARK: Private

    private func clearCopiedPrompt() {
        copiedTimer?.cancel()
        copiedTimer = nil
        if copiedPrompt != nil { copiedPrompt = nil }
    }

    private func mutate(caller: String = #function, _ transition: (inout NotchState) -> [NotchState.Effect]) {
        let before = state.phase
        let effects = transition(&state)
        if state.phase != before {
            DebugHooks.log("phase \(before) -> \(state.phase) (mode=\(state.mode)) from \(caller)")
        }
        for effect in effects {
            switch effect {
            case .markRead(let date):
                preferences.lastSeenDate = date
            case .markPeeked(let date):
                preferences.lastPeekedDate = date
                morningTimer?.cancel()
                morningTimer = nil
            case .startPeekTimer:
                startPeekTimer()
            case .cancelPeekTimer:
                peekTimer?.cancel()
                peekTimer = nil
            case .holdForMorning:
                holdForMorning()
            case .openURL(let url):
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Peeks at the next 5am, or on the first wake or unlock after it, which
    /// check the feed and call `popIfDue` anyway.
    private func holdForMorning() {
        guard morningTimer == nil else { return }
        let at = PopPolicy.nextPeekTime(after: now())
        DebugHooks.log("peek held for the morning, until \(at.formatted(.iso8601))")
        wakeForMorning(in: at.timeIntervalSince(now()))
    }

    private func wakeForMorning(in seconds: TimeInterval) {
        morningTimer = Task { [weak self] in
            // The continuous clock counts time asleep, so a Mac asleep at 5am
            // goes off as it wakes.
            try? await Task.sleep(for: .seconds(max(seconds, 0)), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.morningArrived()
        }
    }

    /// The morning timer went off. Nobody at the Mac (no input for 5 minutes,
    /// which includes a sleeping display) would miss the 12-second peek, so wait
    /// for them: a wake or unlock calls `popIfDue`, and this looks again in 10
    /// minutes in case neither comes.
    func morningArrived() {
        morningTimer = nil
        let idle = Self.idleSeconds()
        DebugHooks.log("morning: idle for \(Int(idle)) s")
        if idle > 5 * 60 {
            wakeForMorning(in: 10 * 60)
        } else {
            popIfDue()
        }
    }

    /// Seconds since the last key press, click or pointer move. Needs no permission.
    private static func idleSeconds() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    private func startPeekTimer() {
        peekTimer?.cancel()
        peekTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled else { return }
            self.peekTimer = nil
            self.mutate { $0.peekTimerFired(isPointerOverPanel: self.isPointerOverPanel()) }
        }
    }

    // MARK: Snapshots

    /// A model frozen in one state, for rendering snapshots.
    static func preview(feed: Feed, mode: Mode, viewMode: ViewMode, cardIndex: Int = 0, dayIndex: Int = 0, unread: Bool, copied: Bool = false) -> NotchModel {
        let defaults = UserDefaults(suiteName: "daily-preview")!
        defaults.removePersistentDomain(forName: "daily-preview")
        let preferences = Preferences(defaults: defaults)
        preferences.lastSeenDate = unread ? nil : feed.latest.date
        let model = NotchModel(preferences: preferences, client: nil)
        model.state = NotchState.preview(feed: feed, mode: mode, cardIndex: cardIndex, dayIndex: dayIndex, unread: unread)
        model.viewMode = viewMode
        if copied {
            // Cards: the card shown. List: the first prompt.
            let card = viewMode == .cards && model.cards.indices.contains(cardIndex) ? model.cards[cardIndex] : model.cards.first { $0.item.isPrompt }
            model.copiedPrompt = card?.item.title
        }
        return model
    }
}
