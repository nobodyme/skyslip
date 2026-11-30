import Foundation

/// When the timer next checks the feed. Launch, wake, unlock and *Check for
/// news now* check on their own; this only decides the timer.
///
/// The blog publishes one day each morning (around 03:30 UTC). Until it lands
/// the app checks every 30 minutes, so a Mac left awake still pops soon after.
/// Once a new day is in, nothing new can come for most of a day, so the timer
/// rests: about 48 checks a day become about 10.
public enum PollSchedule {
    /// How often to check while waiting for the next day.
    public static let interval: TimeInterval = 30 * 60
    /// How long the timer rests after it first sees a new day.
    public static let restAfterNewDay: TimeInterval = 20 * 60 * 60

    /// - Parameters:
    ///   - newestDay: the newest day the app has had, `YYYY-MM-DD`.
    ///   - seenAt: when the app first saw that day.
    ///
    /// The rest ends 20 hours after `seenAt`, but never later than the start of
    /// the next day's date in UTC. A day first seen in the afternoon (the Mac was
    /// asleep all morning) would otherwise push the next morning's check back.
    public static func nextCheck(after now: Date, newestDay: String?, seenAt: Date?) -> Date {
        let soon = now.addingTimeInterval(interval)
        guard let newestDay, let seenAt, let dayStart = utcStart(of: newestDay) else { return soon }
        let nextDayStarts = dayStart.addingTimeInterval(24 * 60 * 60)
        let restUntil = min(seenAt.addingTimeInterval(restAfterNewDay), nextDayStarts)
        return max(soon, restUntil)
    }

    /// Midnight UTC at the start of a `YYYY-MM-DD` date.
    static func utcStart(of day: String) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
