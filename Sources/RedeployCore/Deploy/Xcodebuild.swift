import Foundation

struct Xcodebuild {
    let app: Config.App
    let checkout: URL
    let configuration: String
    let log: URL

    private var project: URL { checkout.appending(path: app.project) }
    private var derivedData: URL { checkout.appending(path: "build/DerivedData-device") }

    func clean() throws {
        guard FileManager.default.fileExists(atPath: derivedData.path) else { return }
        try FileManager.default.removeItem(at: derivedData)
    }

    /// An XcodeGen project is generated, not committed, so it goes stale whenever project.yml changes.
    func generateProject() async throws {
        let folder = project.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: folder.appending(path: "project.yml").path) {
            let output = try await Shell.run("xcodegen", ["generate", "--quiet"], in: folder, log: log)
            guard output.succeeded else {
                throw DeployFailure(kind: .project, message: "xcodegen failed: \(output.stdout.trimmed)")
            }
        }
        guard FileManager.default.fileExists(atPath: project.path) else {
            throw DeployFailure(kind: .project, message: "No Xcode project at \(project.path)")
        }
    }

    func build(number: Int, account: [String]) async throws -> BuiltApp {
        let results = log.deletingLastPathComponent().appending(path: "build.xcresult")
        defer { try? FileManager.default.removeItem(at: results) }

        // An 'id=<udid>' destination makes xcodebuild wait for the phone, and time out if it is locked.
        let arguments = [
            "-project", project.path, "-scheme", app.scheme, "-configuration", configuration,
            "-destination", "generic/platform=iOS",
            "-derivedDataPath", derivedData.path, "-resultBundlePath", results.path,
            "-allowProvisioningUpdates",
        ] + account + ["CURRENT_PROJECT_VERSION=\(number)"]
            + (app.buildSettings ?? [:]).map { "\($0.key)=\($0.value)" }.sorted()
            + [app.buildAction ?? "build"]
        let output = try await Shell.run("xcodebuild", arguments, log: log, timeout: .seconds(20 * 60))
        guard output.succeeded else { throw await BuildFailure.read(results, status: output.status) }

        let product = derivedData.appending(path: "Build/Products/\(configuration)-iphoneos/\(app.productName).app")
        guard FileManager.default.fileExists(atPath: product.path) else {
            throw DeployFailure(kind: .project, message: "The build succeeded but \(product.path) is missing")
        }
        return BuiltApp(url: product)
    }
}

enum BuildFailure {
    private struct Results: Decodable {
        struct Issue: Decodable {
            let message: String
            let sourceURL: String?
        }
        let errors: [Issue]
    }

    static func read(_ results: URL, status: Int32) async -> DeployFailure {
        let output = try? await Shell.run("xcrun", ["xcresulttool", "get", "build-results", "--path", results.path, "--compact"])
        let issues = output.flatMap { try? Self.issues(in: Data($0.stdout.utf8)) } ?? []
        return classify(issues, status: status)
    }

    static func issues(in json: Data) throws -> [DeployFailure.Issue] {
        try JSON.decode(Results.self, from: json).errors.map { issue in
            let source = issue.sourceURL.flatMap(URLComponents.init(string:))
            let line = source?.fragment.flatMap { $0.firstMatch(of: #/StartingLineNumber=(\d+)/#) }.flatMap { Int($0.1) }
            return DeployFailure.Issue(file: source?.path, line: line.map { $0 + 1 }, message: issue.message)
        }
    }

    static func classify(_ issues: [DeployFailure.Issue], status: Int32) -> DeployFailure {
        func mentions(_ texts: String...) -> Bool {
            issues.contains { issue in texts.contains { issue.message.localizedCaseInsensitiveContains($0) } }
        }
        if mentions("No Accounts") {
            return DeployFailure(
                kind: .noAppleAccount, message: "Xcode has no Apple account available to create a profile",
                fix: "Set up the App Store Connect key, as described in the README under Apple account", issues: issues
            )
        }
        if mentions("errSecInternalComponent", "User interaction is not allowed") { return .keychainLocked }
        guard let first = issues.first else {
            return DeployFailure(kind: .build, message: "xcodebuild exited with status \(status)")
        }
        let more = issues.count > 1 ? " (and \(issues.count - 1) more)" : ""
        let isSigning = mentions("provisioning profile", "signing certificate", "requires a development team")
        return DeployFailure(kind: isSigning ? .signing : .build, message: first.text + more, issues: issues)
    }
}
