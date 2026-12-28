import ArgumentParser
import DeployKit
import Foundation

struct Log: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show how the last run went, and its errors.")

    @Argument(help: "App id from the config.") var app: String
    @Flag(help: "Print the full build log.") var full = false
    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await output.reportingFailures {
            let app = try Config.load().app(app)
            guard let run = RunStore().runs(of: app.id).first else {
                throw DeployFailure.neverDeployed(app)
            }
            if full {
                print(try String(contentsOf: run.logURL, encoding: .utf8))
            } else if output.json {
                try printJSON(run)
            } else {
                print("\(app.name), \(Format.relativeDateTime(run.startedAt)), \(run.source.commit) on \(run.source.branch)")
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
