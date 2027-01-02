import Foundation
import Testing
@testable import RedeployCore

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// Runs the real ios-deploy in a throwaway home, with stubs for every tool that reaches the phone, Apple
/// or the Keychain.
private final class Sandbox {
    static let apiKey = "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n"
    static let apiKeyConfig = #""appStoreConnect": {"keyId": "KEY1", "issuerId": "ISSUER1"},"#
    static let failedBuild = "touch \"$SANDBOX/build-failed\"; exit 65"

    let root: URL
    private(set) var output = ""

    init(
        config extra: String = "", keychain: String? = nil, build: String = "", failedInstalls: Int = 0,
        launch: String = "", appDevices: String = "", transport: String = #""localNetwork""#, serve: String = "exec sleep 30"
    ) throws {
        root = try temporaryDirectory().resolvingSymlinksInPath()
        try write("repo/Demo.xcodeproj/project.pbxproj", "")
        try write("repo/.gitignore", ".env\nbuild/\n")
        try git("init", "-q", "-b", "main")
        try git("add", "-A")
        try git("commit", "-qm", "feat: demo")
        try write("home/.config/ios-deploy/config.json", """
        {\(extra) "devices": [{"id": "iphone", "name": "Momo", "udid": "UDID1"}, {"id": "ipad", "name": "Tablet", "udid": "UDID2"}],
         "apps": [{"id": "demo", "name": "Demo", "repo": "\(root.path)/repo", "project": "Demo.xcodeproj",
                   "scheme": "Demo", "bundleId": "org.example.Demo"\(appDevices)}]}
        """)
        try write("devices.json", """
        {"result": {"devices": [{"hardwareProperties": {"udid": "UDID1"}, "deviceProperties": {"name": "Momo"},
          "connectionProperties": {"pairingState": "paired", "transportType": \(transport)}},
          {"hardwareProperties": {"udid": "UDID2"}, "deviceProperties": {"name": "Tablet"},
          "connectionProperties": {"pairingState": "paired", "transportType": "wired"}}]}}
        """)
        try write("errors.json", #"{"errors": [{"issueType": "Error", "message": "No Accounts: Add a new account"}]}"#)
        try profile().write(to: root.appending(path: "profile"))
        if let keychain { try write("keychain", keychain) }

        try stub("security", #"[[ "$1" == show-keychain-info ]] || cat "$SANDBOX/keychain""#)
        try stub("xcrun", """
        case "$*" in
            *"list devices"*) cat "$SANDBOX/devices.json" ;;
            *"build-results"*) cat "$SANDBOX/errors.json" ;;
            *"install app"*)
                echo install >>"$SANDBOX/calls"; echo "$*" >>"$SANDBOX/installs"
                [[ "$(grep -c '^install$' "$SANDBOX/calls")" -gt \(failedInstalls) ]] || { echo "ERROR: Tunnel dropped."; exit 1; } ;;
            *"process launch"*) echo launch >>"$SANDBOX/calls"; \(launch) ;;
        esac
        """)
        try stub("tailscale", """
        case "$1" in
            status) cat "$SANDBOX/tailscale.json" ;;
            serve) echo "tailscale $*" >>"$SANDBOX/calls"; \(serve) ;;
        esac
        """)
        try write("tailscale.json", #"{"BackendState": "Running", "CertDomains": ["mac.example.ts.net"]}"#)
        try stub("xcodebuild", """
        echo "xcodebuild $*" >>"$SANDBOX/calls"
        while [[ $# -gt 0 ]]; do
            case "$1" in
                -derivedDataPath) app="$2/Build/Products/Release-iphoneos/Demo.app" ;;
                -authenticationKeyPath) cp "$2" "$SANDBOX/key-seen"; echo "$2" >"$SANDBOX/key-path" ;;
            esac
            shift
        done
        \(build)
        mkdir -p "$app" && cp "$SANDBOX/profile" "$app/embedded.mobileprovision"
        echo icon >"$app/AppIcon60x60@2x.png"
        plutil -create xml1 "$app/Info.plist" && plutil -insert CFBundleExecutable -string Demo "$app/Info.plist"
        """)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func start(_ arguments: [String] = [], command: [String] = ["run", "demo"]) throws -> Process {
        let process = Process()
        process.executableURL = RedeployCoreTests.root.appending(path: ".build/debug/ios-deploy")
        process.arguments = command + arguments
        process.environment = [
            "HOME": root.appending(path: "home").path,
            "CFFIXED_USER_HOME": root.appending(path: "home").path,
            "PATH": "\(root.path)/bin:/usr/bin:/bin",
            "SANDBOX": root.path,
        ]
        let log = root.appending(path: "output")
        try Data().write(to: log)
        let handle = try FileHandle(forWritingTo: log)
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        return process
    }

    func deploy(_ arguments: String...) throws -> Int32 {
        try wait(for: start(arguments))
    }

    func command(_ command: String...) throws -> Int32 {
        try wait(for: start(command: command))
    }

    private func wait(for process: Process) throws -> Int32 {
        process.waitUntilExit()
        output = read("output")
        return process.terminationStatus
    }

    var runs: [DeployRun] {
        RunStore(root: root.appending(path: "home/Library/Application Support/ios-deploy/runs")).runs(of: "demo")
    }

    var calls: [String] { read("calls").split(separator: "\n").map(String.init) }

    func read(_ path: String) -> String {
        (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? ""
    }

    func write(_ path: String, _ text: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func git(_ arguments: String...) throws {
        let identity = ["-c", "user.name=test", "-c", "user.email=test@example.org", "-c", "commit.gpgsign=false"]
        let git = try Process.run(
            URL(fileURLWithPath: "/usr/bin/git"), arguments: ["-C", root.appending(path: "repo").path] + identity + arguments
        )
        git.waitUntilExit()
        #expect(git.terminationStatus == 0)
    }

    private func stub(_ name: String, _ body: String) throws {
        try write("bin/\(name)", "#!/bin/bash\n\(body)\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: root.appending(path: "bin/\(name)").path
        )
    }
}

@Test func aDeployReportsItsStepsAndRecordsTheInstall() throws {
    let sandbox = try Sandbox()

    #expect(try sandbox.deploy() == 0)

    #expect(sandbox.output.split(separator: "\n").prefix(3) == ["[1/3] Finding the device", "[2/3] Building", "[3/3] Installing"])
    #expect(sandbox.calls.map { $0.split(separator: " ")[0] } == ["xcodebuild", "install"])
    #expect(!sandbox.calls[0].contains("-authenticationKey"))
    let run = try #require(sandbox.runs.first)
    #expect(run.install?.profile.uuid == "UUID1")
    #expect(run.source.branch == "main" && !run.source.uncommittedChanges)
}

@Test func aLockedPhoneDoesNotFailAnInstalledApp() throws {
    let sandbox = try Sandbox(launch: "echo 'BSErrorCodeDescription = Locked'; exit 1")

    #expect(try sandbox.deploy("--launch") == 0)
    #expect(sandbox.runs.first?.install?.launchProblem == "The device is locked")
}

@Test(arguments: ["", Sandbox.failedBuild])
func theAPIKeyReachesTheBuildAndIsDeletedAfterwards(build: String) throws {
    let sandbox = try Sandbox(config: Sandbox.apiKeyConfig, keychain: Data(Sandbox.apiKey.utf8).base64EncodedString(), build: build)

    #expect(try sandbox.deploy() == (build.isEmpty ? 0 : 1))

    #expect(sandbox.calls[0].contains("-authenticationKeyID KEY1 -authenticationKeyIssuerID ISSUER1"))
    #expect(sandbox.read("key-seen") == Sandbox.apiKey)
    #expect(!FileManager.default.fileExists(atPath: sandbox.keyFolder))
}

@Test(arguments: [(nil, "Could not read"), ("bm90IGEga2V5", "is not a base64-encoded .p8 key")])
func anUnusableAPIKeyStopsTheDeployBeforeTheBuild(keychain: String?, error: String) throws {
    let sandbox = try Sandbox(config: Sandbox.apiKeyConfig, keychain: keychain)

    #expect(try sandbox.deploy() == 1)
    #expect(sandbox.output.contains(error))
    #expect(sandbox.calls.isEmpty)
}

@Test func aFailedBuildInstallsNothingAndSaysWhyInJSON() throws {
    let sandbox = try Sandbox(build: Sandbox.failedBuild)

    #expect(try sandbox.deploy("--json") == 1)
    #expect(try JSON.decode(DeployRun.self, from: Data(sandbox.output.utf8)).failure?.kind == .noAppleAccount)
    #expect(sandbox.calls.count == 1)
}

@Test(arguments: [(2, 0), (3, 1)])
func aDroppedInstallIsTriedThreeTimes(failures: Int, status: Int32) throws {
    let sandbox = try Sandbox(failedInstalls: failures)

    #expect(try sandbox.deploy() == status)
    #expect(sandbox.calls.filter { $0 == "install" }.count == 3)
    #expect(sandbox.runs.first?.failure?.message == (status == 0 ? nil : "Install failed after 3 attempts: Tunnel dropped."))
}

@Test func anUnreachablePhoneIsNotBuiltFor() throws {
    let sandbox = try Sandbox(transport: "null")

    #expect(try sandbox.deploy() == 1)
    let run = try #require(sandbox.runs.first)
    #expect(run.failure?.kind == .phoneUnreachable)
    #expect(try String(contentsOf: run.logURL, encoding: .utf8).contains("Momo is not reachable"))
    #expect(sandbox.calls.isEmpty)
}

@Test func eachDeviceKeepsItsOwnRecordOfWhatIsInstalled() throws {
    let sandbox = try Sandbox(appDevices: #", "devices": ["iphone", "ipad"]"#)

    #expect(try sandbox.deploy("--device", "ipad") == 0)

    #expect(sandbox.read("installs").contains("--device UDID2"))
    #expect(sandbox.runs.first?.device == "ipad")
    #expect(try sandbox.command("status", "demo") == 0)
    let lines = sandbox.output.split(separator: "\n")
    #expect(lines.first == "demo: never deployed")
    #expect(lines.dropFirst().first?.hasPrefix("demo (ipad): ? (") == true)

    #expect(try sandbox.deploy() == 0)
    #expect(sandbox.read("installs").contains("--device UDID1"))
    #expect(sandbox.runs.map(\.device) == ["iphone", "ipad"])
}

@Test(arguments: [("ipad", "Demo is not set up for Tablet"), ("watch", "Known: iphone, ipad")])
func anAppGoesOnlyOnItsOwnDevices(device: String, error: String) throws {
    let sandbox = try Sandbox()

    #expect(try sandbox.deploy("--device", device) == 1)
    #expect(sandbox.output.contains(error))
    #expect(sandbox.calls.isEmpty)
}

@Test func aWorktreeIsBuiltOnlyWithTheSameKeysAsTheRepo() throws {
    let sandbox = try Sandbox()
    let worktree = sandbox.root.appending(path: "worktree").path
    try sandbox.git("worktree", "add", "-qb", "feature", worktree)
    try sandbox.write("repo/.env", "KEY=1")

    #expect(try sandbox.deploy("--source", worktree) == 1)
    #expect(sandbox.output.contains("has no .env"))

    try sandbox.write("worktree/.env", "KEY=1")
    #expect(try sandbox.deploy("--source", worktree) == 0)
    try sandbox.git("worktree", "remove", "--force", worktree)
    let run = try #require(sandbox.runs.first)
    #expect(run.source.branch == "feature")
    #expect(run.install?.executables == ["Demo"])
    #expect(FileManager.default.fileExists(atPath: run.iconURL.path))
    #expect(sandbox.calls[0].contains("-project \(worktree)/Demo.xcodeproj"))

    #expect(try sandbox.deploy("--source", root.path) == 1)
    #expect(sandbox.output.contains("is not a checkout of"))
}

@Test(arguments: [SIGTERM, SIGHUP])
func aStoppedDeployDeletesTheAPIKeyAndIsRecorded(signal: Int32) async throws {
    let sandbox = try Sandbox(
        config: Sandbox.apiKeyConfig, keychain: Data(Sandbox.apiKey.utf8).base64EncodedString(),
        build: "touch \"$SANDBOX/building\"; exec sleep 30"
    )
    let deploy = try sandbox.start()
    while !FileManager.default.fileExists(atPath: sandbox.root.appending(path: "building").path) {
        try await Task.sleep(for: .milliseconds(50))
    }

    kill(deploy.processIdentifier, signal)
    deploy.waitUntilExit()

    #expect(!FileManager.default.fileExists(atPath: sandbox.keyFolder))
    #expect(sandbox.runs.first?.failure?.kind == .interrupted)
}

@Test func twoDeploysOfOneAppTakeTurns() throws {
    let sandbox = try Sandbox(build: """
    [[ ! -e "$SANDBOX/busy" ]] || echo overlap >>"$SANDBOX/calls"
    touch "$SANDBOX/busy"; sleep 1; rm "$SANDBOX/busy"
    """)
    let first = try sandbox.start()
    let second = try sandbox.start()
    first.waitUntilExit()
    second.waitUntilExit()

    #expect(sandbox.runs.compactMap(\.install).count == 2)
    #expect(!sandbox.calls.contains("overlap"))
}

@Test func aRemoteDeployServesTheAppUntilThePhoneHasIt() async throws {
    let sandbox = try Sandbox(transport: "null")
    let deploy = try sandbox.start(["--remote", "--json"])
    defer { deploy.terminate() }
    try await poll { sandbox.calls.contains { $0.hasPrefix("tailscale serve") } }

    let link = try #require(sandbox.runs.first?.link)
    let port = try #require(URL(string: link)?.port)
    #expect(link == "https://mac.example.ts.net:\(port)")
    #expect(sandbox.calls.last == "tailscale serve --https=\(port) http://127.0.0.1:\(port)")
    let local = URL(string: "http://127.0.0.1:\(port)")!

    let page = try await URLSession.shared.data(from: local).0
    #expect(String(decoding: page, as: UTF8.self).contains("itms-services://?action=download-manifest&amp;url=\(link)/manifest.plist"))
    let manifest = try await URLSession.shared.data(from: local.appending(path: "manifest.plist")).0
    #expect(String(decoding: manifest, as: UTF8.self).contains("<string>\(link)/app.ipa</string>"))
    let missing = try await URLSession.shared.data(from: local.appending(path: "run.json")).1
    #expect((missing as? HTTPURLResponse)?.statusCode == 404)
    #expect(sandbox.runs.first?.isRunning == true)

    let ipa = try await URLSession.shared.data(from: local.appending(path: "app.ipa")).0
    try ipa.write(to: sandbox.root.appending(path: "app.ipa"))
    let unzip = try Process.run(
        URL(fileURLWithPath: "/usr/bin/unzip"),
        arguments: ["-q", sandbox.root.appending(path: "app.ipa").path, "-d", sandbox.root.appending(path: "ipa").path]
    )
    unzip.waitUntilExit()
    #expect(sandbox.read("ipa/Payload/Demo.app/AppIcon60x60@2x.png") == "icon\n")

    try await poll { sandbox.runs.first?.install != nil }
    deploy.terminate()
    deploy.waitUntilExit()
    #expect(deploy.terminationStatus == 0)
    #expect(sandbox.read("output").contains(link))
    #expect(!sandbox.calls.contains("install"))
}

@Test(arguments: [
    (#"{"BackendState": "Stopped"}"#, "not connected"),
    (#"{"BackendState": "Running", "CertDomains": null}"#, "HTTPS is off"),
])
func aRemoteDeployNeedsTailscaleBeforeItBuilds(status: String, error: String) throws {
    let sandbox = try Sandbox()
    try sandbox.write("tailscale.json", status)

    #expect(try sandbox.deploy("--remote") == 1)
    #expect(sandbox.output.contains(error))
    #expect(sandbox.calls.isEmpty)
}

@Test func aRemoteDeployFailsWhenTailscaleStopsServing() throws {
    let sandbox = try Sandbox(serve: "echo denied; exit 1")

    #expect(try sandbox.deploy("--remote") == 1)
    #expect(sandbox.runs.first?.failure?.message == "tailscale serve stopped: denied")
}

@Test func theExampleConfigLoads() throws {
    let config = try Config.load(from: root.appending(path: "config.example.json"))
    #expect(config.apps.map(\.id) == ["trace", "usc", "hub"])
    #expect(config.defaultDevice.id == "iphone")
    #expect(config.devices(of: try config.app("trace")).map(\.id) == ["iphone"])
    #expect(config.devices(of: try config.app("hub")).map(\.id) == ["iphone", "ipad"])
}

private extension Sandbox {
    var keyFolder: String {
        URL(fileURLWithPath: read("key-path").trimmingCharacters(in: .newlines)).deletingLastPathComponent().path
    }
}
