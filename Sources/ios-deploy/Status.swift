import ArgumentParser
import Foundation
import RedeployCore

struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what is installed, what is not deployed yet, and the last run.")

    @Argument(help: "App id from the config. All apps when left out.") var app: String?
    @Option(name: .customLong("device"), help: "Device id from the config. Every device of an app when left out.")
    var device: String?
    @OptionGroup var output: OutputOptions

    struct Report: Encodable {
        struct Installed: Encodable {
            let version: String
            let commit: String
            let at: Date
            let expiresAt: Date
        }

        let app: String
        let device: String
        let name: String
        let installed: Installed?
        let notDeployed: String?
        let lastRun: DeployRun?
        private let label: String

        private enum CodingKeys: String, CodingKey { case app, device, name, installed, notDeployed, lastRun }

        init(_ app: Config.App, on device: Config.Device, of config: Config) async throws {
            let runs = RunStore().runs(of: app.id).on(device, of: config)
            self.app = app.id
            self.device = device.id
            label = device == config.defaultDevice ? app.id : "\(app.id) (\(device.id))"
            name = app.name
            lastRun = runs.first
            guard let run = runs.lastInstalled, let install = run.install else {
                installed = nil
                notDeployed = nil
                return
            }
            installed = Installed(
                version: install.version, commit: run.source.commit, at: install.at, expiresAt: install.profile.expiresAt
            )
            notDeployed = try await SourceRepo(url: app.repoURL).pendingChanges(since: run.source.commit)?.detail
        }

        var text: String {
            var lines: [String] = []
            if let installed {
                lines.append("\(label): \(installed.version) (\(installed.commit)), installed \(Format.ago(since: installed.at)), expires \(Format.shortDateTime(installed.expiresAt))")
            } else {
                lines.append("\(label): never deployed")
            }
            if let notDeployed { lines.append("  not deployed: \(notDeployed)") }
            if let failure = lastRun?.failure { lines.append("  last run failed: \(failure.message)") }
            if case .running(let step) = lastRun?.state { lines.append("  deploying: \(step.title)") }
            return lines.joined(separator: "\n")
        }
    }

    func run() async throws {
        try await output.reportingFailures {
            let config = try Config.load()
            var reports: [Report] = []
            let only = try device.map { try config.device($0) }
            if let app, let only { _ = try config.device(only.id, for: config.app(app)) }
            for app in try app.map({ [try config.app($0)] }) ?? config.apps {
                for device in config.devices(of: app) where only == nil || device == only {
                    reports.append(try await Report(app, on: device, of: config))
                }
            }
            if output.json { try printJSON(reports) } else { reports.forEach { print($0.text) } }
        }
    }
}
