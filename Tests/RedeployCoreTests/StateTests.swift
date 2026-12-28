import Foundation
import Testing
@testable import RedeployCore

private let now = ISO8601DateFormatter().date(from: "2026-10-30T10:00:00Z")!

@Test func stateSurvivesASaveAndLoad() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = StateStore(url: directory.appending(path: "Redeploy/state.json"))
    var state = PersistedState()
    state.lastRefresh = now
    state.apps["trace"] = RunState(lastLog: "/logs/trace.log", failure: DeployFailure(message: "build failed", at: now))
    state.apps["usc"] = RunState(skipped: true)

    try store.save(state)

    #expect(store.load() == state)
}

@Test func reloadKeepsARunningDeploy() {
    let deploying = Phase.deploying(step: 2, total: 5, title: "Building", startedAt: now)
    #expect(deploying.merging(persisted: DeployFailure(message: "older", at: now), installedAt: nil) == deploying)
}

@Test(arguments: [Phase.idle, .failed(message: "older", at: now - 60)])
func reloadRedrawsASettledPhaseFromTheSavedFailure(_ phase: Phase) {
    let failure = DeployFailure(message: "install failed", at: now)
    #expect(phase.merging(persisted: failure, installedAt: nil) == .failed(message: "install failed", at: now))
    #expect(phase.merging(persisted: nil, installedAt: nil) == .idle)
}

@Test func aFailureIsClearedOnlyByALaterInstall() {
    let failure = DeployFailure(message: "install failed", at: now)
    #expect(Phase.idle.merging(persisted: failure, installedAt: now - 60) == .failed(message: "install failed", at: now))
    #expect(Phase.idle.merging(persisted: failure, installedAt: now + 60) == .idle)
}

@Test func aSourceStartsOneReadAtATimeAndKeepsItsLastOutcome() throws {
    let settled = SourceState.idle(WiFiSync.notVisible)
    let reading = try #require(settled.beginning())

    #expect(reading == .reading(.notVisible))
    #expect(reading.isReading && reading.last == .notVisible)
    #expect(reading.beginning() == nil)
}
