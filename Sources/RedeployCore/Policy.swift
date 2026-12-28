import Foundation

public enum Policy {
    public static let urgentInterval: TimeInterval = 24 * 3600

    public static func isExpiring(expiresAt: Date, now: Date, thresholdDays: Int) -> Bool {
        expiresAt.timeIntervalSince(now) <= TimeInterval(thresholdDays) * 86400
    }

    public static func isUrgent(expiresAt: Date?, now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) <= urgentInterval
    }

    /// "4d", "3h" or "12m" (rounded down), or "Expired" once the date has passed.
    public static func remainingText(until date: Date, now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        guard seconds > 0 else { return "Expired" }
        return unitText(seconds: seconds)
    }

    /// "4d ago", "3h ago" or "12m ago" (rounded down).
    public static func agoText(since date: Date, now: Date) -> String {
        "\(unitText(seconds: max(0, Int(now.timeIntervalSince(date))))) ago"
    }

    private static func unitText(seconds: Int) -> String {
        if seconds >= 86400 { return "\(seconds / 86400)d" }
        return seconds >= 3600 ? "\(seconds / 3600)h" : "\(seconds / 60)m"
    }

    /// "1m 52s" or "48s".
    public static func durationText(seconds: Int) -> String {
        seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
    }
}
