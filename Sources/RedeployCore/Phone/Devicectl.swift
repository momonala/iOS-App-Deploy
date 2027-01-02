import Foundation

/// One device, through Apple's `devicectl`.
public struct Devicectl: Sendable {
    private static let attempts = 3

    private let device: Config.Device

    public init(device: Config.Device) { self.device = device }

    // MARK: - Reading

    public func info() async throws -> DeviceInfo? {
        try JSON.decodeResult(DeviceList.self, from: await json("list", "devices")).find(udid: device.udid)
    }

    public func details() async throws -> PhoneDetails {
        try PhoneDetails.decode(await deviceJSON("info", "details"))
    }

    public func lockState() async throws -> LockState {
        try JSON.decodeResult(LockState.self, from: await deviceJSON("info", "lockState"))
    }

    /// The installed version, or nil when the app is not on the phone.
    public func version(of bundleId: String) async throws -> String? {
        try JSON.decodeResult(InstalledAppList.self, from: await deviceJSON("info", "apps", "--bundle-id", bundleId)).version
    }

    public func crashReports(of processes: Set<String>) async throws -> [CrashReport] {
        try CrashReport.decode(await deviceJSON("info", "files", "--domain-type", "systemCrashLogs"), processes: processes)
    }

    /// Copies a crash report off the phone, unless that was done before.
    public func copy(_ crash: CrashReport) async throws -> URL {
        let local = Locations.crashes.appending(path: crash.fileName)
        guard !FileManager.default.fileExists(atPath: local.path) else { return local }
        try FileManager.default.createDirectory(at: Locations.crashes, withIntermediateDirectories: true)
        let output = try await Shell.run("xcrun", [
            "devicectl", "device", "copy", "from", "--device", device.udid,
            "--domain-type", "systemCrashLogs", "--source", crash.fileName, "--destination", local.path,
        ], timeout: .seconds(90))
        guard output.succeeded, FileManager.default.fileExists(atPath: local.path) else {
            throw DeployFailure(kind: .phoneUnreachable, message: "Couldn't copy the crash report. Is \(device.name) reachable?")
        }
        return local
    }

    // MARK: - Deploying

    public func requireReachable() async throws {
        guard try await info()?.transport != nil else {
            throw DeployFailure(
                kind: .phoneUnreachable, message: "\(device.name) is not reachable",
                fix: "Unlock \(device.name) and check it is on the same Wi-Fi"
            )
        }
    }

    func install(_ app: URL, log: URL) async throws {
        let problem = await problem(["install", "app", app.path], log: log)
        try Task.checkCancellation()
        if let problem {
            throw DeployFailure(kind: .installFailed, message: "Install failed after \(Self.attempts) attempts: \(problem)")
        }
    }

    /// Nil once the app is running. iOS refuses to launch anything while the phone is locked.
    func launchProblem(_ bundleId: String, log: URL) async -> String? {
        await problem(["process", "launch", "--terminate-existing", bundleId], log: log)
    }

    /// Runs a command until it works, and returns the last error if it never does. The Wi-Fi connection
    /// to the phone drops often enough that a single failure means nothing.
    private func problem(_ command: [String], log: URL) async -> String? {
        let arguments = ["devicectl", "device"] + command.prefix(2) + ["--device", device.udid] + command.dropFirst(2)
        var problem: String?
        for attempt in 1...Self.attempts where !Task.isCancelled {
            if attempt > 1 { try? await Task.sleep(for: .seconds(3)) }
            do {
                let output = try await Shell.run("xcrun", arguments, log: log, timeout: .seconds(5 * 60))
                if output.succeeded { return nil }
                problem = Self.errorMessage(in: output.stdout)
            } catch {
                problem = DeployFailure(error).message
            }
        }
        return problem
    }

    /// "ERROR: The application failed to launch. (com.apple… error 10002 (0x2712))" without the codes.
    static func errorMessage(in output: String) -> String {
        if output.contains("BSErrorCodeDescription = Locked") { return "The device is locked" }
        guard let match = output.firstMatch(of: #/ERROR: (.+?)(?: \(\S+ error .*)?(?:\n|$)/#) else {
            return "devicectl gave no reason, see the log"
        }
        return String(match.1)
    }

    private func deviceJSON(_ arguments: String...) async throws -> Data {
        try await json(["device"] + arguments + ["--device", device.udid])
    }

    private func json(_ arguments: String...) async throws -> Data { try await json(arguments) }

    private func json(_ arguments: [String]) async throws -> Data {
        let output = try await Shell.run("xcrun", ["devicectl"] + arguments + ["--json-output", "-"], timeout: .seconds(30))
        guard output.succeeded else {
            throw DeployFailure(kind: .phoneUnreachable, message: Self.errorMessage(in: output.stderr))
        }
        return Data(output.stdout.utf8)
    }
}
