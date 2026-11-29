import Foundation

/// Formats a `YYYY-MM-DD` day the way the blog does: as a calendar day, the
/// same everywhere (read at noon UTC), in British English.
public enum DayFormat {
    private static func date(_ day: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd HH:mm"
        return parser.date(from: "\(day) 12:00")
    }

    private static func format(_ day: String, _ pattern: String) -> String {
        guard let date = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate(pattern)
        return formatter.string(from: date)
    }

    /// "Sunday"
    public static func weekday(_ day: String) -> String { format(day, "EEEE") }
    /// "Sat"
    public static func weekdayShort(_ day: String) -> String { format(day, "EEE") }
    /// "29 November"
    public static func dayMonth(_ day: String) -> String { format(day, "d MMMM") }
}
