import ArgumentParser
import Foundation
import RedeployCore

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
            var devices: [Check] = []
            for device in config.devices { devices.append(await check(device, isDefault: device == config.defaultDevice)) }
            let checks = [
                await tool("xcodebuild", "-version"),
                await tool("xcodegen", "--version"),
            ] + devices + [
                await Check("Login keychain") {
                    try await Signing.requireUnlockedKeychain()
                    return "unlocked"
                },
                await account(config),
                await tailscale(),
            ] + config.apps.flatMap { app in config.devices(of: app).compactMap { expiry(app, on: $0, of: config) } }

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

    /// Only the default device has to be around for a deploy without --device.
    private func check(_ device: Config.Device, isDefault: Bool) async -> Check {
        let check = await Check(device.name) {
            let devicectl = Devicectl(device: device)
            try await devicectl.requireReachable()
            guard try await devicectl.details().developerModeEnabled else {
                throw DeployFailure(
                    kind: .phoneUnreachable, message: "Developer Mode is off",
                    fix: "On \(device.name): Settings > Privacy & Security > Developer Mode"
                )
            }
            return "reachable"
        }
        guard !isDefault, check.result == .problem else { return check }
        return Check(check.name, .warning, check.detail, fix: check.fix)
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

    private func expiry(_ app: Config.App, on device: Config.Device, of config: Config) -> Check? {
        guard let install = RunStore().runs(of: app.id).on(device, of: config).lastInstalled?.install else { return nil }
        let name = config.title(app, on: device)
        let profile = install.profile
        let isCertificate = profile.expiresAt == profile.certificateExpirationDate
        let detail = "\(isCertificate ? "certificate" : "profile") expires \(Format.shortDateTime(profile.expiresAt))"
        guard Expiry.isNear(profile.expiresAt) else { return Check(name, .ok, detail) }
        return Check(name, .warning, detail, fix: isCertificate
            ? "Create a new Apple Development certificate in Xcode, under Settings > Accounts, then deploy again"
            : "ios-deploy run \(app.id)\(device == config.defaultDevice ? "" : " --device \(device.id)")")
    }
}
