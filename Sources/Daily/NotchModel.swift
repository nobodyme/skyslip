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

/// What the notch shows and why. All state changes go through here.
@MainActor
final class NotchModel: ObservableObject {
    enum Mode: Equatable {
        /// Nothing: the notch looks like a notch. (Hovering it shows the pill.)
        case hidden
        /// Small wings either side of the notch: today's sections and the count.
        case pill
        /// Once a day: today's top story, then back to the pill.
        case peek
        /// Pulled down: the whole day, as List or Cards.
        case expanded
    }

    @Published private(set) var mode: Mode = .hidden
    @Published private(set) var feed: Feed?
    @Published var viewMode: ViewMode {
        didSet { preferences.viewMode = viewMode }
    }
    @Published private(set) var cardIndex = 0
    /// Which way the last card move went: 1 to the next card, -1 back. The next
    /// card comes up from below and the previous one back down from above.
    @Published private(set) var cardStep = 1
    /// The prompt just copied, for 2 seconds, so its button can say so.
    @Published private(set) var copiedPrompt: String?
    /// Which day is pulled down: 0 is today, up to 6 is a week back.
    @Published private(set) var dayIndex = 0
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

    init(preferences: Preferences, client: FeedClient?) {
        self.preferences = preferences
        self.client = client
        self.viewMode = preferences.viewMode
    }

    var isUnread: Bool {
        guard let feed else { return false }
        return PopPolicy.isUnread(feedDate: feed.latest.date, lastSeen: preferences.lastSeenDate)
    }

    /// The day being read when pulled down.
    var day: Feed.Day? {
        guard let feed, feed.days.indices.contains(dayIndex) else { return feed?.latest }
        return feed.days[dayIndex]
    }

    var cards: [Card] { day?.cards ?? [] }

    // MARK: Feed

    /// - Parameter asked: true for *Check for news now*. Someone who asked gets
    ///   the peek whatever the hour.
    func refresh(asked: Bool = false) async {
        guard let client else { return }
        do {
            let result = try await client.fetch()
            preferences.noteNewestDay(result.feed.latest.date, at: Date())
            DebugHooks.log("feed \(result.changed ? "changed" : "unchanged (304)"), newest day \(result.feed.latest.date)")
            if result.changed || feed == nil { show(result.feed, asked: asked) } else { popIfDue(asked: asked) }
        } catch {
            NSLog("couldn't fetch the feed: \(error)")
            DebugHooks.log("feed check failed: \(error)")
            // Offline on wake: a peek held for the morning still goes out.
            popIfDue(asked: asked)
        }
        didRefresh()
    }

    func show(_ new: Feed, asked: Bool = false) {
        if new.latest.date != feed?.latest.date {
            // A new day arrived: start from it.
            cardIndex = 0
            dayIndex = 0
        }
        feed = new
        if !new.days.indices.contains(dayIndex) { dayIndex = 0; cardIndex = 0 }
        popIfDue(asked: asked)
    }

    /// Pops for a new day (once), or shows the pill while the day is unread.
    /// A day that lands outside the peek hours shows the pill and peeks in the
    /// person's morning (see `PopPolicy.peekHours`).
    func popIfDue(asked: Bool = false) {
        guard let feed, mode != .expanded else { return }
        if PopPolicy.shouldPeek(feedDate: feed.latest.date, lastSeen: preferences.lastSeenDate, lastPeeked: preferences.lastPeekedDate) {
            guard canPop() else {
                if mode == .hidden { set(.pill) }
                return
            }
            guard asked || PopPolicy.isPeekHour(now()) else {
                if mode == .hidden { set(.pill) }
                holdForMorning()
                return
            }
            morningTimer?.cancel()
            morningTimer = nil
            preferences.lastPeekedDate = feed.latest.date
            set(.peek)
            collapsePeekLater()
        } else if isUnread, mode == .hidden {
            set(.pill)
        } else if !isUnread, mode == .pill {
            set(.hidden)
        }
    }

    // MARK: What people do

    func expand() {
        guard feed != nil else { return }
        // The notch is about today: reopening starts there, wherever they'd paged back to.
        if dayIndex != 0 { show(day: 0) }
        markRead()
        set(.expanded)
    }

    func hideForToday() {
        markRead()
        set(.hidden)
    }

    func collapse() {
        set(isUnread ? .pill : .hidden)
    }

    func hoverNotch() {
        if mode == .hidden, feed != nil { set(.pill) }
    }

    func leavePill() {
        if mode == .pill, !isUnread { set(.hidden) }
    }

    func open(_ url: URL) {
        markRead()
        NSWorkspace.shared.open(url)
        set(.hidden)
    }

    /// True if there was a card to move to.
    @discardableResult func nextCard() -> Bool { moveCard(by: 1) }
    @discardableResult func previousCard() -> Bool { moveCard(by: -1) }

    /// "‹ Sat": the day before, in the notch, or on the blog past the oldest one here.
    func showOlderDay() {
        guard let feed else { return }
        switch feed.older(than: dayIndex) {
        case .day(let index): show(day: index)
        case .blog(let link): open(link.url)
        case .none: break
        }
    }

    /// "Mon ›"
    func showNewerDay() {
        if let index = feed?.newer(than: dayIndex) { show(day: index) }
    }

    func showToday() { show(day: 0) }

    private func show(day index: Int) {
        guard index != dayIndex else { return }
        dayIndex = index
        cardStep = 1
        cardIndex = 0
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

    private func moveCard(by step: Int) -> Bool {
        let next = cardIndex + step
        guard cards.indices.contains(next) else { return false }
        cardStep = step
        cardIndex = next
        return true
    }

    private func markRead() {
        guard let feed else { return }
        if (preferences.lastSeenDate ?? "") < feed.latest.date { preferences.lastSeenDate = feed.latest.date }
    }

    private func set(_ new: Mode, caller: String = #function) {
        DebugHooks.log("set \(new) from \(caller)")
        if new != .peek { peekTimer?.cancel() }
        mode = new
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

    private func collapsePeekLater() {
        peekTimer?.cancel()
        peekTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled else { return }
            // Still being read: check again shortly.
            if self.isPointerOverPanel() { self.collapsePeekLater(); return }
            if self.mode == .peek { self.collapse() }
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
        model.feed = feed
        model.mode = mode
        model.viewMode = viewMode
        model.dayIndex = dayIndex
        model.cardIndex = cardIndex
        if copied {
            // Cards: the card shown. List: the first prompt.
            let card = viewMode == .cards && model.cards.indices.contains(cardIndex) ? model.cards[cardIndex] : model.cards.first { $0.item.isPrompt }
            model.copiedPrompt = card?.item.title
        }
        return model
    }
}
