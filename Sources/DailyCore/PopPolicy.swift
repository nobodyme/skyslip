import Foundation

/// When the notch should get someone's attention. Kept deliberately quiet: an
/// attention-grabbing surface that pops too often becomes noise and gets quit.
public enum PopPolicy {
    /// The local hours the notch may peek in: 5am until 6pm. The blog publishes
    /// at about 03:35 UTC, which is the evening before in the Americas. A day
    /// that lands in someone's evening or night waits for their morning, so it
    /// peeks on the morning of its own date. The pill still shows it's there.
    public static let peekHours = 5..<18

    public static func isPeekHour(_ now: Date, calendar: Calendar = .current) -> Bool {
        peekHours.contains(calendar.component(.hour, from: now))
    }

    /// `now` inside the peek hours, otherwise the next 5am.
    public static func nextPeekTime(after now: Date, calendar: Calendar = .current) -> Date {
        if isPeekHour(now, calendar: calendar) { return now }
        let beforeDawn = calendar.component(.hour, from: now) < peekHours.lowerBound
        let day = beforeDawn ? now : calendar.date(byAdding: .day, value: 1, to: now)!
        return calendar.date(bySettingHour: peekHours.lowerBound, minute: 0, second: 0, of: day)!
    }

    /// The day hasn't been opened (or hidden for the day) yet. Days are
    /// `YYYY-MM-DD`, so comparing the strings compares the dates.
    public static func isUnread(feedDate: String, lastSeen: String?) -> Bool {
        guard let lastSeen else { return true }
        return feedDate > lastSeen
    }

    /// Pop the top story once per day: only for an unread day it hasn't popped for yet.
    public static func shouldPeek(feedDate: String, lastSeen: String?, lastPeeked: String?) -> Bool {
        guard isUnread(feedDate: feedDate, lastSeen: lastSeen) else { return false }
        guard let lastPeeked else { return true }
        return feedDate > lastPeeked
    }
}
