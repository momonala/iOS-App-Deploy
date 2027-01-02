import Foundation
import Testing
@testable import RedeployCore

private let start = date("2026-10-30T10:00:00Z")

private func save(_ state: DeployRun.State, minute: Int, device: String? = "iphone", in store: RunStore) throws {
    let startedAt = start + Double(minute) * 60
    try store.save(DeployRun(
        app: "demo", device: device, startedAt: startedAt,
        source: .init(checkout: "/repo", commit: "abc", subject: "feat: x", branch: "main", uncommittedChanges: false, commitCount: 1),
        configuration: "Release", launches: false, log: store.newLog(for: "demo", at: startedAt).path, state: state
    ))
}

private func installed(minute: Int) throws -> DeployRun.State {
    .installed(install: .init(
        at: start + Double(minute) * 60, version: "1.0", build: "1", profile: try ProvisioningProfile(data: profile()),
        executables: [], launchProblem: nil
    ))
}

private let failed = DeployRun.State.failed(step: .build, at: start, failure: DeployFailure(kind: .build, message: "no"))

@Test func aRunIsInterruptedOnlyOnceNoDeployHoldsTheLock() async throws {
    let store = RunStore(root: try temporaryDirectory())
    var lock: RunLock? = try await store.lock("demo") {}
    try save(.running(step: .build), minute: 0, in: store)

    #expect(store.runs(of: "demo").first?.isRunning == true)

    withExtendedLifetime(lock) {}
    lock = nil
    // A process that another test is starting can hold a copy of the lock for a moment.
    try await poll { store.runs(of: "demo").first?.failure?.kind == .interrupted }
}

@Test func pruningKeepsTheNewestTenAndTheLastInstall() throws {
    let store = RunStore(root: try temporaryDirectory())
    try save(installed(minute: 0), minute: 0, in: store)
    try save(installed(minute: 1), minute: 1, in: store)
    for minute in 2...12 { try save(failed, minute: minute, in: store) }

    try store.prune("demo")

    let kept = store.runs(of: "demo").map(\.startedAt.timeIntervalSince1970)
    #expect(kept == ([12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 1].map { (start + $0 * 60).timeIntervalSince1970 }))
}

@Test func pruningKeepsWhatIsInstalledOnEveryDevice() throws {
    let store = RunStore(root: try temporaryDirectory())
    try save(installed(minute: 0), minute: 0, device: "ipad", in: store)
    for minute in 1...11 { try save(installed(minute: minute), minute: minute, in: store) }

    try store.prune("demo")

    #expect(store.runs(of: "demo").map(\.device) == Array(repeating: "iphone", count: 10) + ["ipad"])
}

@Test func aRunSavedWithoutADeviceWentToTheDefaultOne() throws {
    let store = RunStore(root: try temporaryDirectory())
    try save(failed, minute: 0, device: nil, in: store)
    let config = try JSON.decode(Config.self, from: Data("""
    {"devices": [{"id": "iphone", "name": "Momo", "udid": "1"}, {"id": "ipad", "name": "Tablet", "udid": "2"}], "apps": []}
    """.utf8))

    #expect(store.runs(of: "demo").on(config.devices[0], of: config).count == 1)
    #expect(store.runs(of: "demo").on(config.devices[1], of: config).isEmpty)
}

@Test func aRunThatDiedStaysInterruptedWhileALaterOneIsRunning() async throws {
    let store = RunStore(root: try temporaryDirectory())
    let lock = try await store.lock("demo") {}
    try save(.running(step: .build), minute: 0, in: store)
    try save(.running(step: .build), minute: 1, in: store)

    let runs = store.runs(of: "demo")
    withExtendedLifetime(lock) {}

    #expect(runs.map(\.isRunning) == [true, false])
    #expect(runs.last?.failure?.kind == .interrupted)
}
