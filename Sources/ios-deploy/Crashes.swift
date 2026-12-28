import ArgumentParser
import DeployKit
import Foundation

struct Crashes: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List an app's crash reports on the phone and copy the newest to this Mac.")

    @Argument(help: "App id from the config.") var app: String
    @OptionGroup var output: OutputOptions

    struct Report: Encodable {
        let crashes: [CrashReport]
        let newest: String?
    }

    func run() async throws {
        try await output.reportingFailures {
            let config = try Config.load()
            let app = try config.app(app)
            guard let install = RunStore().runs(of: app.id).lastInstalled?.install else {
                throw DeployFailure.neverDeployed(app)
            }
            let phone = Devicectl(device: config.device)
            let crashes = try await phone.crashReports(of: install.executables)
            let newest = if let crash = crashes.first { try await phone.copy(crash).path } else { String?.none }

            if output.json { return try printJSON(Report(crashes: crashes, newest: newest)) }
            guard let newest else { return print("No crash reports for \(app.name)") }
            crashes.forEach { print("\(Format.dateTime($0.date))  \($0.fileName)") }
            print("newest: \(newest)")
        }
    }
}
