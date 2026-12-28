import AppKit
import DeployKit

enum Phase: Equatable {
    case idle
    case deploying(step: Int, total: Int, title: String, startedAt: Date)
    case failed(message: String, at: Date)

    var isDeploying: Bool { if case .deploying = self { true } else { false } }
    var isFailed: Bool { if case .failed = self { true } else { false } }
}

enum OnPhone: Equatable {
    case checking, installed(String), notInstalled, unavailable
}

/// What the run files say about one app.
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
    let config: Config.App
    let lastRun: DeployRun?
    let lastInstall: DeployRun?
    let icon: NSImage?
    let phase: Phase
    let skipped: Bool
    let pending: PendingChanges?
    let onPhone: OnPhone
    let phoneProfile: InstalledProfile?
    let extensionProfiles: [InstalledProfile]
    let crashes: [CrashReport]

    var id: String { config.id }
    var install: DeployRun.Install? { lastInstall?.install }
    var validity: DateInterval? { Expiry.validity(of: install, onPhone: phoneProfile) }
}
