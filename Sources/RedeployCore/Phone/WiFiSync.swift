import Foundation

/// Battery and installed profiles, which only `pymobiledevice3` can read. It sees the phone while macOS's
/// Wi-Fi sync does, which comes and goes.
public struct WiFiSync: Sendable {
    public static let tool = "pymobiledevice3"

    private let device: Config.Device

    public init(device: Config.Device) { self.device = device }

    public static var isInstalled: Bool { (try? Shell.locate(tool)) != nil }

    public func battery() async throws -> BatterySnapshot {
        let readAt = Date.now
        return try BatterySnapshot.decode(await read("diagnostics", "battery", "single"), readAt: readAt)
    }

    public func installedProfiles() async throws -> [InstalledProfile] {
        try InstalledProfile.decode(await read("provision", "list"))
    }

    private func read(_ arguments: String...) async throws -> Data {
        let output = try await Shell.run(Self.tool, arguments + ["--udid", device.udid], timeout: .seconds(30))
        guard output.succeeded else {
            throw DeployFailure(kind: .phoneUnreachable, message: "\(device.name) is not visible to Wi-Fi sync")
        }
        return Data(output.stdout.utf8)
    }
}
