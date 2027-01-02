import AppKit
import RedeployCore

enum Phase: Equatable {
    case idle
    case deploying(step: Int, total: Int, title: String, startedAt: Date)
    case failed(message: String, at: Date)

    var isDeploying: Bool { if case .deploying = self { true } else { false } }
    var isFailed: Bool { if case .failed = self { true } else { false } }
}

enum OnDevice: Equatable {
    case checking, installed(String), notInstalled, unavailable
}

/// One app on one device.
struct Target: Hashable {
    let appID: String
    let deviceID: String
    let isDefaultDevice: Bool

    /// The app id alone on the default device, so that its saved ticks still apply.
    var key: String { isDefaultDevice ? appID : "\(appID)@\(deviceID)" }
}

/// What the run files say about one app on one device.
struct RunHistory {
    let runs: [DeployRun]
    let icon: NSImage?

    var last: DeployRun? { runs.first }
    var lastInstall: DeployRun? { runs.lastInstalled }

    init(_ runs: [DeployRun]) {
        self.runs = runs
        icon = runs.lastInstalled.flatMap { NSImage(contentsOf: $0.iconURL) }
    }
}

struct AppStatus: Identifiable {
    let target: Target
    let config: Config.App
    let device: Config.Device
    let lastRun: DeployRun?
    let lastInstall: DeployRun?
    let icon: NSImage?
    let phase: Phase
    let skipped: Bool
    let pending: PendingChanges?
    let onDevice: OnDevice
    let deviceProfile: InstalledProfile?
    let extensionProfiles: [InstalledProfile]
    let crashes: [CrashReport]

    var id: String { target.key }
    var install: DeployRun.Install? { lastInstall?.install }
    var validity: DateInterval? { Expiry.validity(of: install, onPhone: deviceProfile) }
}
