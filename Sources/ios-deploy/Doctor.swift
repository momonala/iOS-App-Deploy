import ArgumentParser
import DeployKit
import Foundation

struct Doctor: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Check everything a deploy needs.")

    @OptionGroup var output: OutputOptions

    struct Check: Encodable {
        enum Result: String, Encodable { case ok, warning, problem }

        let name: String
        let result: Result
        let detail: String
        let fix: String?

        init(_ name: String, _ result: Result, _ detail: String, fix: String? = nil) {
            self.name = name
            self.result = result
            self.detail = detail
            self.fix = fix
        }

        /// Turns a thrown failure into a failed check.
        init(_ name: String, _ detail: () async throws -> String) async {
            do {
                self.init(name, .ok, try await detail())
            } catch {
                let failure = DeployFailure(error)
                self.init(name, .problem, failure.message, fix: failure.fix)
            }
        }
    }

    func run() async throws {
        try await output.reportingFailures {
            let config = try Config.load()
            let checks = [
                await tool("xcodebuild", "-version"),
                await tool("xcodegen", "--version"),
                await phone(config),
                await Check("Login keychain") {
                    try await Signing.requireUnlockedKeychain()
                    return "unlocked"
                },
                await account(config),
                await tailscale(),
            ] + config.apps.compactMap(expiry)

            if output.json {
                try printJSON(checks)
            } else {
                for check in checks {
                    print("\(check.result.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)) \(check.name): \(check.detail)")
                    if let fix = check.fix { print("         fix: \(fix)") }
                }
            }
            if checks.contains(where: { $0.result == .problem }) { throw ExitCode.failure }
        }
    }

    private func tool(_ name: String, _ versionArgument: String) async -> Check {
        await Check(name) {
            let output = try await Shell.run(name, [versionArgument])
            guard output.succeeded else { throw DeployFailure(kind: .missingTool, message: output.stderr) }
            return output.stdout.split(separator: "\n").joined(separator: ", ")
        }
    }

    private func phone(_ config: Config) async -> Check {
        await Check("Phone") {
            let phone = Devicectl(device: config.device)
            try await phone.requireReachable()
            guard try await phone.details().developerModeEnabled else {
                throw DeployFailure(
                    kind: .phoneUnreachable, message: "Developer Mode is off",
                    fix: "On the phone: Settings > Privacy & Security > Developer Mode"
                )
            }
            return "\(config.device.name) is reachable"
        }
    }

    private func tailscale() async -> Check {
        let name = "Tailscale"
        do {
            return Check(name, .ok, try await Tailscale.host())
        } catch {
            let failure = DeployFailure(error)
            return Check(name, .warning, "\(failure.message), so --remote won't work", fix: failure.fix)
        }
    }

    private func account(_ config: Config) async -> Check {
        let name = "Apple account"
        guard let account = config.appStoreConnect else {
            return Check(
                name, .warning, "no App Store Connect key, so a build that needs a new profile may fail",
                fix: "Follow the README under Apple account"
            )
        }
        return await Check(name) {
            try await Signing(account: account).apiKey()
            return "App Store Connect key \(account.keyId)"
        }
    }

    private func expiry(_ app: Config.App) -> Check? {
        guard let install = RunStore().runs(of: app.id).lastInstalled?.install else { return nil }
        let profile = install.profile
        let isCertificate = profile.expiresAt == profile.certificateExpirationDate
        let detail = "\(isCertificate ? "certificate" : "profile") expires \(Format.shortDateTime(profile.expiresAt))"
        guard Expiry.isNear(profile.expiresAt) else { return Check(app.name, .ok, detail) }
        return Check(app.name, .warning, detail, fix: isCertificate
            ? "Create a new Apple Development certificate in Xcode, under Settings > Accounts, then deploy again"
            : "ios-deploy run \(app.id)")
    }
}
