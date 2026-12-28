import ArgumentParser
import DeployKit
import Foundation

struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what is installed, what is not deployed yet, and the last run.")

    @Argument(help: "App id from the config. All apps when left out.") var app: String?
    @OptionGroup var output: OutputOptions

    struct Report: Encodable {
        struct Installed: Encodable {
            let version: String
            let commit: String
            let at: Date
            let expiresAt: Date
        }

        let app: String
        let name: String
        let installed: Installed?
        let notDeployed: String?
        let lastRun: DeployRun?

        init(_ app: Config.App) async throws {
            let runs = RunStore().runs(of: app.id)
            self.app = app.id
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
                lines.append("\(app): \(installed.version) (\(installed.commit)), installed \(Format.ago(since: installed.at)), expires \(Format.shortDateTime(installed.expiresAt))")
            } else {
                lines.append("\(app): never deployed")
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
            for app in try app.map({ [try config.app($0)] }) ?? config.apps { reports.append(try await Report(app)) }
            if output.json { try printJSON(reports) } else { reports.forEach { print($0.text) } }
        }
    }
}
