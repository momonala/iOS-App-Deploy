import Foundation
import Testing
@testable import RedeployCore

private let now = ISO8601DateFormatter().date(from: "2026-10-30T10:00:00Z")!
private let day: TimeInterval = 86400

@Test(arguments: [(4 * day + 1, false), (4 * day, true), (-day, true)])
func expiringAtOrUnderTheThreshold(secondsLeft: TimeInterval, expected: Bool) {
    #expect(Policy.isExpiring(expiresAt: now + secondsLeft, now: now, thresholdDays: 4) == expected)
}

@Test(arguments: [(day + 1, false), (day, true)])
func urgentWithinADayOfExpiry(secondsLeft: TimeInterval, expected: Bool) {
    #expect(Policy.isUrgent(expiresAt: now + secondsLeft, now: now) == expected)
}

@Test(arguments: [(5 * day - 1, "4d"), (day - 1, "23h"), (3599, "59m"), (0, "Expired")])
func remainingTimeRoundsDownToOneUnit(secondsLeft: TimeInterval, expected: String) {
    #expect(Policy.remainingText(until: now + secondsLeft, now: now) == expected)
}

@Test(arguments: [(2 * day, "2d ago"), (-30, "0m ago")])
func agoTextNeverGoesNegative(secondsPassed: TimeInterval, expected: String) {
    #expect(Policy.agoText(since: now - secondsPassed, now: now) == expected)
}

@Test(arguments: [(59, "59s"), (60, "1m 0s"), (112, "1m 52s")])
func durationText(seconds: Int, expected: String) {
    #expect(Policy.durationText(seconds: seconds) == expected)
}

@Test(arguments: [
    (PendingChanges.Size.commits(1, files: 1), "1 new commit", "1 new commit · 1 file"),
    (.commits(3, files: 7), "3 new commits", "3 new commits · 7 files"),
    (.rewritten(files: 7), "7 files changed", "7 files changed"),
    (.unknown, "Changed", "Changed"),
])
func pendingChangesText(size: PendingChanges.Size, summary: String, detail: String) {
    let pending = PendingChanges(size: size, latestSubject: "feat: x")
    #expect(pending.summary == summary)
    #expect(pending.detail == detail)
}
