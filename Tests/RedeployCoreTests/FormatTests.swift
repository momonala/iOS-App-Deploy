import Foundation
import Testing
@testable import RedeployCore

private let now = date("2026-10-30T10:00:00Z")
private let day: TimeInterval = 86400

@Test(arguments: [(30 * day + 1, false), (30 * day, true), (-day, true)])
func warnsFromThirtyDaysBeforeExpiry(secondsLeft: TimeInterval, expected: Bool) {
    #expect(Expiry.isNear(now + secondsLeft, now: now) == expected)
}

@Test(arguments: [(5 * day - 1, "4d"), (day - 1, "23h"), (3599, "59m")])
func remainingTimeRoundsDownToOneUnit(secondsLeft: TimeInterval, expected: String) {
    #expect(Format.remaining(until: now + secondsLeft, now: now) == expected)
}

@Test(arguments: [(2 * day, "2d ago"), (-30, "0m ago")])
func agoNeverGoesNegative(secondsPassed: TimeInterval, expected: String) {
    #expect(Format.ago(since: now - secondsPassed, now: now) == expected)
}

@Test(arguments: [(59, "59s"), (60, "1m 0s"), (112, "1m 52s")])
func duration(seconds: TimeInterval, expected: String) {
    #expect(Format.duration(seconds) == expected)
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
