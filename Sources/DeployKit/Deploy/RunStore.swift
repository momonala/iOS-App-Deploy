import Foundation

/// The history of deploys: `runs/<app>/<time>/run.json`, with the log next to it.
public struct RunStore: Sendable {
    public static let recordName = "run.json"
    private static let keptRuns = 10

    private let root: URL

    public init(root: URL = Locations.runs) { self.root = root }

    /// Newest first.
    public func runs(of app: String) -> [DeployRun] {
        var runs = savedRuns(of: app)
        // The lock is free once a deploy is over, however it ended. Reading again tells one that has just
        // finished from one that died.
        if runs.first?.isRunning == true, let lock = try? RunLock(directory(of: app)) {
            withExtendedLifetime(lock) { runs = savedRuns(of: app).map(interruptedIfRunning) }
        }
        return runs
    }

    func newLog(for app: String, at date: Date) throws -> URL {
        let run = directory(of: app).appending(path: Format.formatter("yyyyMMdd-HHmmss-SSS").string(from: date))
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        let log = run.appending(path: "build.log")
        try Data().write(to: log)
        return log
    }

    func append(_ line: String, toLogOf run: DeployRun) throws {
        let log = try FileHandle(forWritingTo: run.logURL)
        try log.seekToEnd()
        try log.write(contentsOf: Data("\n\(line)\n".utf8))
    }

    func save(_ run: DeployRun) throws {
        try JSON.encode(run).write(to: run.directory.appending(path: Self.recordName), options: .atomic)
    }

    /// Waits for any other deploy of the same app, since both would write to the same build folder.
    func lock(_ app: String, onWait: () -> Void) async throws -> RunLock {
        try FileManager.default.createDirectory(at: directory(of: app), withIntermediateDirectories: true)
        var hasReported = false
        while true {
            if let lock = try RunLock(directory(of: app)) { return lock }
            if !hasReported { onWait() }
            hasReported = true
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Keeps the newest runs and each device's last successful one, which says what is on it.
    func prune(_ app: String) throws {
        let runs = savedRuns(of: app)
        let lastInstalled = Dictionary(grouping: runs, by: \.device).values.compactMap(\.lastInstalled)
        for run in runs.dropFirst(Self.keptRuns) where !lastInstalled.contains(run) {
            try FileManager.default.removeItem(at: run.directory)
        }
    }

    private func savedRuns(of app: String) -> [DeployRun] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory(of: app), includingPropertiesForKeys: nil)) ?? []
        let runs = folders
            .compactMap { try? JSON.decode(DeployRun.self, from: Data(contentsOf: $0.appending(path: Self.recordName))) }
            .sorted { $0.log > $1.log }
        // A run only starts once the one before it is over.
        return runs.prefix(1) + runs.dropFirst().map(interruptedIfRunning)
    }

    private func interruptedIfRunning(_ run: DeployRun) -> DeployRun {
        guard case .running(let step) = run.state else { return run }
        var run = run
        run.state = .failed(step: step, at: run.startedAt, failure: .interrupted)
        return run
    }

    private func directory(of app: String) -> URL { root.appending(path: app) }
}

/// Held for the length of a deploy, and released by the system if the process dies.
final class RunLock: Sendable {
    private let descriptor: Int32

    /// Nil while another process holds it.
    init?(_ directory: URL) throws {
        descriptor = open(directory.appending(path: "lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
    }

    deinit { close(descriptor) }
}
