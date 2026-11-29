/// When the notch should get someone's attention. Kept deliberately quiet: an
/// attention-grabbing surface that pops too often becomes noise and gets quit.
public enum PopPolicy {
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
