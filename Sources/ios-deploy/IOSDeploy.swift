import ArgumentParser
import Foundation
import RedeployCore

@main
struct IOSDeploy: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ios-deploy",
        abstract: "Build my iOS apps and install them on my iPhone or iPad.",
        discussion: "Apps are listed in ~/.config/ios-deploy/config.json. Exit code 0 means it worked.",
        subcommands: [Run.self, Status.self, Log.self, Crashes.self, Doctor.self]
    )
}

struct DeviceOptions: ParsableArguments {
    @Option(name: .customLong("device"), help: "Device id from the config. The first one when left out.")
    var id: String?
}

struct OutputOptions: ParsableArguments {
    @Flag(help: "Print JSON.") var json = false

    /// Reports a failure in the format that was asked for, then exits with 1.
    func reportingFailures(_ body: () async throws -> Void) async throws {
        do {
            try await body()
        } catch let exit as ExitCode {
            throw exit
        } catch {
            let failure = DeployFailure(error)
            if json { try printJSON(NotStarted(failure: failure)) } else { printError(failure) }
            throw ExitCode.failure
        }
    }
}

func printJSON(_ value: some Encodable) throws {
    print(String(decoding: try JSON.encode(value), as: UTF8.self))
}

func printError(_ failure: DeployFailure) {
    var lines = ["error: \(failure.message)"]
    if failure.issues.count > 1 { lines += failure.issues.prefix(15).map { "  \($0.text)" } }
    if let fix = failure.fix { lines.append("fix: \(fix)") }
    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
}
