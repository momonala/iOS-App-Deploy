import Foundation

public enum Expiry {
    static let warningPeriod: TimeInterval = 30 * 86400

    public static func isNear(_ date: Date, now: Date = .now) -> Bool {
        date.timeIntervalSince(now) <= warningPeriod
    }

    /// How long the installed app is good for. The phone's own profile counts only when it is newer than
    /// the deployed one, as after a deploy straight from Xcode.
    public static func validity(of install: DeployRun.Install?, onPhone: InstalledProfile?) -> DateInterval? {
        if let onPhone, onPhone.creationDate > install?.profile.creationDate ?? .distantPast {
            return DateInterval(start: onPhone.creationDate, end: onPhone.expirationDate)
        }
        return install.map { DateInterval(start: $0.profile.creationDate, end: $0.profile.expiresAt) }
    }
}

public enum Format {
    /// "Wed 4 Nov, 09:55"
    public static func dateTime(_ date: Date) -> String { formatter("EEE d MMM, HH:mm", locale: "en_GB").string(from: date) }

    /// "04 Nov. 26 09:55"
    public static func shortDateTime(_ date: Date) -> String { formatter("dd MMM. yy HH:mm").string(from: date) }

    /// "today 07:41", or the full date for any other day.
    public static func relativeDateTime(_ date: Date, now: Date = .now) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? "today \(formatter("HH:mm").string(from: date))" : dateTime(date)
    }

    /// "4d", "3h" or "12m" (rounded down).
    public static func remaining(until date: Date, now: Date) -> String {
        unit(seconds: Int(date.timeIntervalSince(now)))
    }

    /// "4d ago", "3h ago" or "12m ago" (rounded down).
    public static func ago(since date: Date, now: Date = .now) -> String {
        "\(unit(seconds: Int(now.timeIntervalSince(date)))) ago"
    }

    /// "1m 52s" or "48s".
    public static func duration(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        return seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
    }

    private static func unit(seconds: Int) -> String {
        let seconds = max(0, seconds)
        if seconds >= 86400 { return "\(seconds / 86400)d" }
        return seconds >= 3600 ? "\(seconds / 3600)h" : "\(seconds / 60)m"
    }

    static func formatter(_ format: String, locale: String = "en_US_POSIX", timeZone: TimeZone = .current) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: locale)
        formatter.dateFormat = format
        return formatter
    }
}
