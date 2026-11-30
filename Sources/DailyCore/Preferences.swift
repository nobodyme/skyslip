import Foundation

/// List or Cards. The choice is remembered, like `daily-view` on the blog.
public enum ViewMode: String, CaseIterable, Sendable {
    case list, cards
}

/// What the app remembers between launches, in `UserDefaults`.
public final class Preferences: @unchecked Sendable {
    public static let defaultFeedURL = URL(string: "https://thecuriousengineer.dev/daily/latest.json")!

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private enum Key {
        static let viewMode = "viewMode"
        static let lastSeenDate = "lastSeenDate"
        static let lastPeekedDate = "lastPeekedDate"
        static let etag = "feedETag"
        static let feedURL = "feedURL"
        static let launchedBefore = "launchedBefore"
        static let newestDay = "newestDay"
        static let newestDaySeenAt = "newestDaySeenAt"
    }

    /// Cards until someone picks List: one story at a time, in its colour, stands
    /// out more than another list of links.
    public var viewMode: ViewMode {
        get { defaults.string(forKey: Key.viewMode).flatMap(ViewMode.init(rawValue:)) ?? .cards }
        set { defaults.set(newValue.rawValue, forKey: Key.viewMode) }
    }

    /// The newest day the person has opened (or hidden for the day).
    public var lastSeenDate: String? {
        get { defaults.string(forKey: Key.lastSeenDate) }
        set { defaults.set(newValue, forKey: Key.lastSeenDate) }
    }

    /// The newest day the notch has popped for, so it pops once per day.
    public var lastPeekedDate: String? {
        get { defaults.string(forKey: Key.lastPeekedDate) }
        set { defaults.set(newValue, forKey: Key.lastPeekedDate) }
    }

    /// The feed's ETag, so an unchanged feed comes back as an empty 304.
    public var etag: String? {
        get { defaults.string(forKey: Key.etag) }
        set { defaults.set(newValue, forKey: Key.etag) }
    }

    /// The newest day the feed has brought, and when the app first saw it. The
    /// timer rests after a new day (see `PollSchedule`).
    public private(set) var newestDay: String? {
        get { defaults.string(forKey: Key.newestDay) }
        set { defaults.set(newValue, forKey: Key.newestDay) }
    }

    public private(set) var newestDaySeenAt: Date? {
        get { defaults.object(forKey: Key.newestDaySeenAt) as? Date }
        set { defaults.set(newValue, forKey: Key.newestDaySeenAt) }
    }

    /// Records `day` as seen at `now` if it's newer than the newest day so far.
    /// A day seen again, or an older one from a stale copy, keeps the first time.
    public func noteNewestDay(_ day: String, at now: Date) {
        if let newestDay, day <= newestDay { return }
        newestDay = day
        newestDaySeenAt = now
    }

    /// Where to read the feed from. Override with
    /// `defaults write com.nobodyme.daily feedURL <url>` (a `file://` URL works too),
    /// or the `DAILY_FEED_URL` environment variable.
    public var feedURL: URL {
        if let env = ProcessInfo.processInfo.environment["DAILY_FEED_URL"], let url = URL(string: env) {
            return url
        }
        if let saved = defaults.string(forKey: Key.feedURL), let url = URL(string: saved) {
            return url
        }
        return Self.defaultFeedURL
    }

    /// Forget what was read and popped, so the current day pops again.
    public func resetReadState() {
        defaults.removeObject(forKey: Key.lastSeenDate)
        defaults.removeObject(forKey: Key.lastPeekedDate)
    }

    /// True once, on the very first launch.
    public func isFirstLaunch() -> Bool {
        if defaults.bool(forKey: Key.launchedBefore) { return false }
        defaults.set(true, forKey: Key.launchedBefore)
        return true
    }
}
