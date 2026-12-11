import AppKit
import CoreGraphics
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

    @Published private(set) var state: NotchState {
        didSet {
            // Listen reads the day on screen: paging to another day, or a new
            // edition arriving, stops it.
            if let listening, state.day?.date != listening.briefing.date {
                stopListening(because: "the day changed to \(state.day?.date ?? "none")")
            }
        }
    }
    /// The day being read aloud, if it is (Listen).
    @Published private(set) var listening: Listening?
    @Published var viewMode: ViewMode {
        didSet {
            preferences.viewMode = viewMode
            // The sheet sits over a card; List has none.
            if viewMode != .cards { closePromptSheet() }
        }
    }
    /// Which of ↑ and ↓ brings the next card, swapped from the right-click menu.
    @Published var cardArrowKeys: CardArrowKeys {
        didSet {
            preferences.cardArrowKeys = cardArrowKeys
            DebugHooks.log("cardArrowKeys \(cardArrowKeys.rawValue)")
        }
    }
    /// Where the app currently lives: in the notch (or top-centre without one),
    /// or as a menu bar icon (auto-selected when another app occupies the notch,
    /// or toggled from the right-click menu).
    @Published var placement: Placement = .notch
    /// Non-nil when the newest visible day is earlier than today's local date
    /// (e.g. Tuesday morning before Tuesday's edition releases at 9:00 AM).
    @Published private(set) var waitingStatus: WaitingStatus?
    /// The prompt just copied, for 2 seconds, so its button can say so.
    @Published private(set) var copiedPrompt: String?
    /// Long prompts opened past their 7-line fold in List, by their text. Kept
    /// here, not in the view, as the views are rebuilt after every change.
    @Published private(set) var openListPrompts: Set<String> = []
    @Published var geometry: NotchGeometry = .preview
    /// Bumped to rebuild the views from scratch (see NotchController's occlusion handling).
    @Published var renderToken = 0
    /// Set once at launch; nil in snapshots.
    var updates: Updates?

    /// Whether the notch can be seen right now. False in a full-screen app's
    /// space, where a pop would go unseen, so it waits until they're back.
    var canPop: () -> Bool = { true }

    /// Whether someone has interacted with the Mac recently (within 5 minutes).
    /// Avoids playing the 12-second morning peek to an empty desk.
    var isUserPresent: () -> Bool = { NotchModel.idleSeconds() <= 5 * 60 }

    /// Whether the pointer is over the panel right now. The peek stays while
    /// it's being read. Set by NotchController from the real pointer position.
    var isPointerOverPanel: () -> Bool = { false }

    /// Called after every feed check (however it went) so AppDelegate can set
    /// the next timed poll.
    var didRefresh: () -> Void = {}

    /// The current time and calendar, injectable for debug hooks and tests.
    var now: () -> Date = Date.init
    var calendar: () -> Calendar = { .current }

    private let preferences: Preferences
    private let client: FeedClient?
    /// The full unfiltered feed as fetched from disk or network (may include
    /// a future-dated day held until 9:00 AM local time).
    private var rawFeed: Feed?
    private var peekTimer: Task<Void, Never>?
    private var releaseTimer: Task<Void, Never>?
    private var idleRetryTimer: Task<Void, Never>?
    private var midnightTimer: Task<Void, Never>?
    private var copiedTimer: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    /// Exists only while a day is being read aloud.
    private var listener: Listener?

    init(preferences: Preferences, client: FeedClient?) {
        self.preferences = preferences
        self.client = client
        self.viewMode = preferences.viewMode
        self.cardArrowKeys = preferences.cardArrowKeys
        self.state = NotchState(lastSeenDate: preferences.lastSeenDate, lastPeekedDate: preferences.lastPeekedDate)
    }

    var mode: Mode { state.mode }
    var feed: Feed? { state.feed }

    /// Top inset inside Peek and Expanded views: clears the physical notch (or
    /// top-centre menu bar strip) in Notch mode, or uses tight popover padding
    /// when anchored beneath the menu bar icon.
    var topInset: CGFloat { placement == .menuBar ? 6 : geometry.notchHeight }

    /// Menu item label for switching placement from the right-click menu.
    var movePlacementTitle: String {
        if placement == .menuBar {
            return geometry.hasNotch ? "Move to Notch" : "Move to Top Center"
        }
        return "Move to Menu Bar"
    }

    /// Saves and applies an explicit user placement choice.
    func setPlacement(_ next: Placement) {
        preferences.placement = next
        guard placement != next else { return }
        DebugHooks.log("placement \(placement.rawValue) -> \(next.rawValue)")
        placement = next
    }

    /// Picks the starting placement at launch: honours any saved user choice;
    /// otherwise stays in the notch unless another app already occupies it.
    func resolveInitialPlacement(hasNotch: Bool, competingNotchOwner: String?) {
        if let saved = preferences.placement {
            placement = saved
            DebugHooks.log("placement restored: \(saved.rawValue)")
            return
        }
        if hasNotch, let owner = competingNotchOwner {
            placement = .menuBar
            DebugHooks.log("detected competing notch app (\(owner)); starting in menu bar")
        } else {
            placement = .notch
        }
    }

    /// How tall the peek is: its top story, up to 4 lines, plus the heading and
    /// buttons. Measured by laying out the peek once per top story and top inset,
    /// then reused, since the panel's frame is asked for on every mouse move.
    var peekHeight: CGFloat {
        guard let day = feed?.latest else { return topInset + 190 }
        let key = PeekKey(top: (day.topStory ?? day.cards.first)?.item, count: day.count, topInset: topInset)
        if let cached = peekHeightCache, cached.key == key { return cached.height }
        let height = PeekView.height(model: self, day: day)
        peekHeightCache = (key, height)
        return height
    }

    private struct PeekKey: Equatable {
        let top: Feed.Item?
        let count: Int
        let topInset: CGFloat
    }

    private var peekHeightCache: (key: PeekKey, height: CGFloat)?
    var dayIndex: Int { state.dayIndex }
    /// Today's edition isn't out yet, so the latest day says which one it shows.
    var showsWaitingLine: Bool { dayIndex == 0 && waitingStatus != nil }
    var cardIndex: Int { state.cardIndex }
    var cardStep: Int { state.cardStep }
    var isUnread: Bool { state.isUnread }
    var day: Feed.Day? { state.day }
    var cards: [Card] { state.cards }
    var isPromptSheetOpen: Bool { state.isPromptSheetOpen }
    var latestFetchedDay: String? { rawFeed?.latest.date }

    // MARK: Feed

    func refresh() async {
        // Deduplicate overlapping triggers (wake burst, timer, manual refresh).
        if let refreshTask {
            await refreshTask.value
            return
        }
        guard let client else { return }
        let task = Task { @MainActor [weak self] in
            defer { self?.refreshTask = nil }
            do {
                let result = try await client.fetch()
                guard let self else { return }
                DebugHooks.log("feed \(result.changed ? "changed" : "unchanged (304)"), newest fetched \(result.feed.latest.date)")
                if result.changed || self.rawFeed == nil {
                    self.show(result.feed)
                } else {
                    self.popIfDue()
                }
            } catch {
                NSLog("couldn't fetch the feed: \(error)")
                DebugHooks.log("feed check failed: \(error)")
                // Offline on wake: a held edition whose 9:00 AM has passed still releases.
                self?.popIfDue()
            }
        }
        refreshTask = task
        await task.value
        didRefresh()
    }

    func show(_ new: Feed) {
        rawFeed = new
        reconcileRelease()
    }

    /// Re-evaluates the local 9:00 AM release gate and pops for a new day if due.
    func popIfDue() {
        reconcileRelease()
    }

    // MARK: What people do

    func expand() {
        // While a day is read aloud, open on it rather than on today.
        let day = listening.flatMap { listening in feed?.days.firstIndex { $0.date == listening.briefing.date } } ?? 0
        mutate { $0.expand(day: day) }
        syncIdleRetry()
    }

    func hideForToday() {
        clearCopiedPrompt()
        mutate { $0.hideForToday() }
        syncIdleRetry()
    }

    func collapse() {
        clearCopiedPrompt()
        mutate { $0.collapse() }
        syncIdleRetry()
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
        guard url.isSafeHTTPS else { return }
        clearCopiedPrompt()
        mutate { $0.open(url) }
        syncIdleRetry()
    }

    /// Collapses the panel before opening Sparkle's dialog so the floating
    /// notch (above the menu bar) never covers the update prompt.
    func checkForUpdates() {
        collapse()
        updates?.checkForUpdates()
    }

    /// Collapses the panel before opening the standard About window so the
    /// floating notch doesn't sit on top of it.
    func showAbout() {
        collapse()
        AboutAndFeedback.showAbout()
    }

    /// Collapses the panel before opening the browser for a bug report,
    /// matching `open(_:)`.
    func reportBug() {
        collapse()
        AboutAndFeedback.reportBug(hasNotch: geometry.hasNotch)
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

    /// "Show full prompt": the card's whole prompt in a sheet over it.
    func openPromptSheet() {
        state.openPromptSheet()
        DebugHooks.log("promptSheet open=\(state.isPromptSheetOpen) card=\(state.cardIndex)")
    }

    /// The sheet's × or Esc. Moving to another card or day closes it too (NotchState).
    func closePromptSheet() {
        guard state.isPromptSheetOpen else { return }
        state.closePromptSheet()
        DebugHooks.log("promptSheet open=false")
    }

    /// List's "Show full prompt" opens a long prompt in place; "Show less" folds it.
    func toggleListPrompt(_ prompt: String) {
        if openListPrompts.remove(prompt) == nil { openListPrompts.insert(prompt) }
        DebugHooks.log("listPrompt open=\(openListPrompts.contains(prompt)) chars=\(prompt.count)")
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

    /// A link in the panel: opens the URL and hides the panel.
    func follow(_ url: URL) {
        open(url)
    }

    // MARK: Listen

    /// Reads the day on screen aloud, from the top. Only ever on a press: the
    /// app never starts talking on its own.
    func listen() {
        guard let day else { return }
        stopListening(because: "restarted")
        let listener = Listener(briefing: Briefing(day: day))
        listener.onStory = { [weak self, weak listener] story in
            guard let self, let listener, listener === self.listener else { return }
            self.listening?.story = story
            self.listening?.isPaused = listener.isPaused
            if story != nil, let card = self.listening?.current?.card { self.state.showCard(card) }
            DebugHooks.log("listen story \(story.map(String.init) ?? "opening") card \(self.listening?.current?.card ?? -1)")
        }
        listener.onFinish = { [weak self, weak listener] in
            guard let self, let listener, listener === self.listener else { return }
            self.stopListening(because: "finished")
        }
        self.listener = listener
        listening = Listening(briefing: listener.briefing)
        DebugHooks.log("listen start \(day.date), \(listener.briefing.stories.count) stories")
        listener.play(from: nil)
    }

    /// Play/pause, from the player, the menu or Space.
    func toggleListening() {
        guard let listener else { return }
        if listener.isPaused { listener.resume() } else { listener.pause() }
        listening?.isPaused = listener.isPaused
        DebugHooks.log("listen \(listener.isPaused ? "paused" : "resumed")")
    }

    func listenNext() {
        guard let listener, listener.next() else { return }
        listening?.isPaused = false
    }

    func listenPrevious() {
        guard let listener else { return }
        listener.previous()
        listening?.isPaused = false
        listening?.story = listener.story
    }

    /// Stops reading and lets the synthesizer go: nothing of Listen is left running.
    func stopListening() {
        stopListening(because: "stopped")
    }

    private func stopListening(because reason: String) {
        guard listener != nil || listening != nil else { return }
        listener?.stop()
        listener = nil
        listening = nil
        DebugHooks.log("listen stop (\(reason))")
    }

    // MARK: Release schedule

    /// Applies the local 9:00 AM release gate to `rawFeed`, updates `waitingStatus`,
    /// pushes any newly released days into `state`, and arms the release/midnight/idle timers.
    private func reconcileRelease() {
        guard let rawFeed else { return }
        let currentNow = now()
        let currentCal = calendar()
        let snapshot = PopPolicy.releasedFeed(from: rawFeed, at: currentNow, calendar: currentCal)

        if waitingStatus != snapshot.waitingStatus {
            waitingStatus = snapshot.waitingStatus
            DebugHooks.log("waitingStatus=\(snapshot.waitingStatus?.label ?? "none") isYesterday=\(snapshot.waitingStatus?.isYesterday ?? false)")
        }

        let visibleCanPop = canPop() && isUserPresent()
        if let visible = snapshot.visible {
            if state.feed != visible {
                mutate { $0.receive(visible, canPop: visibleCanPop) }
            } else {
                mutate { $0.popIfDue(canPop: visibleCanPop) }
            }
        }

        scheduleReleaseTimer(for: snapshot.nextRelease, from: currentNow)
        scheduleMidnightTimer(from: currentNow, calendar: currentCal)
        syncIdleRetry()
    }

    private func scheduleReleaseTimer(for target: Date?, from currentNow: Date) {
        releaseTimer?.cancel()
        releaseTimer = nil
        guard let target else { return }
        let delay = max(target.timeIntervalSince(currentNow), 0)
        DebugHooks.log("release held until \(target.formatted(.iso8601)) (\(Int(delay / 60)) min)")
        releaseTimer = Task { [weak self] in
            // Continuous clock counts time asleep, so a Mac asleep past 9:00 AM
            // fires immediately on wake.
            try? await Task.sleep(for: .seconds(delay), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.releaseTimer = nil
            self.reconcileRelease()
        }
    }

    private func scheduleMidnightTimer(from currentNow: Date, calendar: Calendar) {
        midnightTimer?.cancel()
        midnightTimer = nil
        guard let nextMidnight = PopPolicy.nextMidnight(after: currentNow, calendar: calendar) else { return }
        let delay = max(nextMidnight.timeIntervalSince(currentNow), 1)
        midnightTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.midnightTimer = nil
            self.reconcileRelease()
        }
    }

    /// While a newly released day is waiting for an idle desk to wake up, re-check
    /// every 60 seconds (in addition to wake/unlock events) so sitting down at
    /// 9:02 AM fires promptly without burning CPU when nothing is pending.
    private func syncIdleRetry() {
        let needsIdleRetry = state.phase == .unreadPill(pendingPeek: true) && canPop() && !isUserPresent()
        if !needsIdleRetry {
            idleRetryTimer?.cancel()
            idleRetryTimer = nil
            return
        }
        guard idleRetryTimer == nil else { return }
        DebugHooks.log("peek held while idle (idle=\(Int(Self.idleSeconds()))s); checking again in 60s")
        idleRetryTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.idleRetryTimer = nil
            self.reconcileRelease()
        }
    }

    /// Seconds since the last key press, click or pointer move. Needs no permission.
    static func idleSeconds() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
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
            case .startPeekTimer:
                startPeekTimer()
            case .cancelPeekTimer:
                peekTimer?.cancel()
                peekTimer = nil
            case .openURL(let url):
                guard url.isSafeHTTPS else { break }
                NSWorkspace.shared.open(url)
            }
        }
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

    #if DEBUG
    // MARK: Snapshots

    /// A model frozen in one state, for rendering snapshots.
    static func preview(
        feed: Feed,
        mode: Mode,
        viewMode: ViewMode,
        cardIndex: Int = 0,
        dayIndex: Int = 0,
        unread: Bool,
        copied: Bool = false,
        promptSheetOpen: Bool = false,
        waitingStatus: WaitingStatus? = nil,
        placement: Placement = .notch,
        listening: Listening? = nil,
        geometry: NotchGeometry = .preview
    ) -> NotchModel {
        let defaults = UserDefaults(suiteName: "daily-preview")!
        defaults.removePersistentDomain(forName: "daily-preview")
        let preferences = Preferences(defaults: defaults)
        preferences.lastSeenDate = unread ? nil : feed.latest.date
        let model = NotchModel(preferences: preferences, client: nil)
        model.placement = placement
        model.state = NotchState.preview(feed: feed, mode: mode, cardIndex: cardIndex, dayIndex: dayIndex, unread: unread, promptSheetOpen: promptSheetOpen)
        model.viewMode = viewMode
        model.waitingStatus = waitingStatus
        model.geometry = geometry
        model.listening = listening
        if copied {
            // Cards: the card shown. List: the first prompt.
            let card = viewMode == .cards && model.cards.indices.contains(cardIndex) ? model.cards[cardIndex] : model.cards.first { $0.item.isPrompt }
            model.copiedPrompt = card?.item.title
        }
        return model
    }
    #endif
}
