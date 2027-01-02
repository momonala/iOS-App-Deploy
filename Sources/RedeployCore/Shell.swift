import Foundation

public enum Shell {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: String
        public let stderr: String

        public var succeeded: Bool { status == 0 }
    }

    /// Runs a tool to completion. With `log`, both streams are appended to that file as they arrive and
    /// returned as `stdout`.
    ///
    /// Output goes through files rather than pipes, because a grandchild that inherits a pipe keeps it
    /// open after the tool itself has exited.
    public static func run(
        _ tool: String,
        _ arguments: [String],
        in directory: URL? = nil,
        log: URL? = nil,
        timeout: Duration = .seconds(60)
    ) async throws -> Output {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "ios-deploy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let stdoutURL = log ?? scratch.appending(path: "stdout")
        let stdout = try appendingHandle(stdoutURL)
        let start = try stdout.offset()
        let stderrURL = scratch.appending(path: "stderr")
        let stderr = log == nil ? try appendingHandle(stderrURL) : stdout

        let process = Process()
        process.executableURL = try locate(tool)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = stderr

        let status = try await withThrowingTaskGroup(of: Int32.self) { group in
            group.addTask { try await exitStatus(of: process) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw DeployFailure(kind: .timedOut, message: "\(tool) took longer than \(timeout.formatted(.units()))")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
        try Task.checkCancellation()
        return Output(status: status, stdout: try text(of: stdoutURL, from: start), stderr: log == nil ? try text(of: stderrURL) : "")
    }

    public static func locate(_ tool: String) throws -> URL {
        if tool.contains("/") { return URL(fileURLWithPath: tool) }
        let candidates = environment["PATH", default: ""].split(separator: ":").map { URL(fileURLWithPath: "\($0)/\(tool)") }
        guard let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw DeployFailure(kind: .missingTool, message: "\(tool) is not installed")
        }
        return found
    }

    /// A menu bar app inherits launchd's bare PATH, and `xcode-select` may point at the command line
    /// tools, which can't build for a phone.
    private static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        let home = URL.homeDirectory.path
        environment["PATH"] = [environment["PATH"], "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin:/bin:/usr/sbin:/sbin"]
            .compactMap { $0 }.joined(separator: ":")
        environment["DEVELOPER_DIR"] = environment["DEVELOPER_DIR"] ?? "/Applications/Xcode.app/Contents/Developer"
        return environment
    }()

    private static func exitStatus(of process: Process) async throws -> Int32 {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    private static func appendingHandle(_ url: URL) throws -> FileHandle {
        if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url) }
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        return handle
    }

    private static func text(of url: URL, from offset: UInt64 = 0) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        try handle.seek(toOffset: offset)
        return String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
    }
}
