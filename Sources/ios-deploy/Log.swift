import ArgumentParser
import Foundation
import RedeployCore

struct Log: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show how the last run went, and its errors.")

    @Argument(help: "App id from the config.") var app: String
    @Flag(help: "Print the full build log.") var full = false
    @Option(name: .customLong("device"), help: "Device id from the config. The latest run on any device when left out.")
    var device: String?
    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await output.reportingFailures {
            let config = try Config.load()
            let app = try config.app(app)
            var runs = RunStore().runs(of: app.id)
            if let device { runs = runs.on(try config.device(device, for: app), of: config) }
            guard let run = runs.first else {
                throw DeployFailure.neverDeployed(app)
            }
            if full {
                print(try String(contentsOf: run.logURL, encoding: .utf8))
            } else if output.json {
                try printJSON(run)
            } else {
                let name = try config.title(app, on: config.device(run.device))
                print("\(name), \(Format.relativeDateTime(run.startedAt)), \(run.source.commit) on \(run.source.branch)")
                switch run.state {
                case .running(let step): print("running: \(step.title)")
                case .installed: print("installed")
                case .failed(_, _, let failure): printError(failure)
                }
                print("log: \(run.log)")
            }
        }
    }
}
