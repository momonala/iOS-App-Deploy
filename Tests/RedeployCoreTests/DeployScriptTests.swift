import Foundation
import Testing
@testable import RedeployCore

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// Runs the real deploy-ios.sh in a throwaway home, with stubs for every tool that reaches the phone,
/// Apple, the Keychain or cert-exp.
private final class Sandbox {
    static let bundleId = "org.example.Demo"
    static let apiKey = "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n"
    static let apiKeyConfig = #""appStoreConnect": {"keyId": "KEY1", "issuerId": "ISSUER1"},"#

    let root = FileManager.default.temporaryDirectory.appending(path: "deploy-\(UUID().uuidString)")
    private(set) var output: [ScriptLine] = []

    init(config extra: String = "", keychain: String? = nil, build: String = "", failedInstalls: Int = 0) throws {
        try write("home/code/projects/certificate-expiration/.keep", "")
        try write("repo/Demo.xcodeproj/.keep", "")
        try write("config.json", """
        {\(extra) "device": {"name": "Momo", "udid": "UDID1"}, "thresholdDays": 4,
         "apps": [{"id": "demo", "name": "Demo", "repo": "\(root.path)/repo", "project": "Demo.xcodeproj",
                   "scheme": "Demo", "bundleId": "\(Self.bundleId)"}]}
        """)
        try write("devices.json", """
        {"result": {"devices": [{"hardwareProperties": {"platform": "iOS", "udid": "UDID1"},
          "deviceProperties": {"name": "Momo"},
          "connectionProperties": {"pairingState": "paired", "transportType": "localNetwork"}}]}}
        """)
        if let keychain { try write("keychain", keychain) }

        try stub("bin/sleep", "")
        try stub("bin/uv", #"echo "cert-exp ${*:5}" >>"$SANDBOX/calls""#)
        try stub("bin/security", #"cat "$SANDBOX/keychain""#)
        try stub("bin/xcrun", """
        case "$*" in
            *"list devices"*) cp "$SANDBOX/devices.json" "${@: -1}" ;;
            *"install app"*)
                echo install >>"$SANDBOX/calls"
                [[ "$(grep -c '^install$' "$SANDBOX/calls")" -gt \(failedInstalls) ]] ;;
            *"process launch"*) echo launch >>"$SANDBOX/calls" ;;
        esac
        """)
        try stub("xcode/usr/bin/xcodebuild", """
        echo "xcodebuild $*" >>"$SANDBOX/calls"
        while [[ $# -gt 0 ]]; do
            case "$1" in
                -derivedDataPath) app="$2/Build/Products/Release-iphoneos/Demo.app" ;;
                -authenticationKeyPath) cp "$2" "$SANDBOX/key-seen"; echo "$2" >"$SANDBOX/key-path" ;;
            esac
            shift
        done
        \(build)
        mkdir -p "$app" && echo profile >"$app/embedded.mobileprovision"
        """)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func deploy(_ arguments: String...) throws -> Int32 {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = repoRoot.appending(path: "scripts/deploy-ios.sh")
        process.arguments = ["demo"] + arguments
        process.environment = [
            "HOME": root.appending(path: "home").path,
            "PATH": "\(root.path)/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "DEVELOPER_DIR": root.appending(path: "xcode").path,
            "REDEPLOY_CONFIG": root.appending(path: "config.json").path,
            "REDEPLOY_LOG_FILE": root.appending(path: "log").path,
            "SANDBOX": root.path,
        ]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        output = String(decoding: data, as: UTF8.self).split(separator: "\n").map { ScriptLine(String($0)) }
        return process.terminationStatus
    }

    var errors: [String] {
        output.compactMap { if case .error(let message) = $0 { message } else { nil } }
    }

    var calls: [String] { read("calls").split(separator: "\n").map(String.init) }

    var installed: URL { root.appending(path: "home/Library/Application Support/Redeploy/installed") }

    func read(_ path: String) -> String {
        (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? ""
    }

    private func write(_ path: String, _ text: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func stub(_ path: String, _ body: String) throws {
        try write(path, "#!/bin/bash\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appending(path: path).path)
    }
}

@Test func aDeployReportsItsStepsAndRecordsTheInstall() throws {
    let sandbox = try Sandbox()

    #expect(try sandbox.deploy("--no-launch") == 0)

    #expect(sandbox.output.filter { $0 != .other } == [
        .step(index: 1, total: 5, title: "Finding the device"),
        .step(index: 2, total: 5, title: "Clearing expiring provisioning profiles"),
        .step(index: 3, total: 5, title: "Building"),
        .step(index: 4, total: 5, title: "Installing on Momo"),
        .step(index: 5, total: 5, title: "Checking certificate expiry"),
    ])
    #expect(sandbox.calls.first == "cert-exp clear --bundle-id org.example.Demo --expiring-within 4")
    #expect(sandbox.calls.last?.hasSuffix("embedded.mobileprovision --bundle-id org.example.Demo") == true)
    #expect(!sandbox.calls.contains("launch"))

    let record = try InstallRecord.load(from: sandbox.installed.appending(path: "org.example.Demo.json"))
    #expect(record.device == "Momo")
    #expect(record.configuration == "Release")
    #expect(FileManager.default.fileExists(
        atPath: sandbox.installed.appending(path: "org.example.Demo.mobileprovision").path
    ))
}

@Test func withoutAnAPIKeyTheBuildUsesXcodesLogin() throws {
    let sandbox = try Sandbox()

    #expect(try sandbox.deploy("--no-certs") == 0)

    #expect(sandbox.calls.map { $0.split(separator: " ")[0] } == ["xcodebuild", "install", "launch"])
    #expect(!sandbox.calls[0].contains("-authenticationKey"))
}

@Test(arguments: ["", "echo 'Demo.swift:1: error: no such module'; exit 65"])
func theAPIKeyReachesTheBuildAndIsDeletedAfterwards(build: String) throws {
    let sandbox = try Sandbox(
        config: Sandbox.apiKeyConfig, keychain: Data(Sandbox.apiKey.utf8).base64EncodedString(), build: build
    )

    #expect(try sandbox.deploy("--no-certs", "--no-launch") == (build.isEmpty ? 0 : 1))

    #expect(sandbox.calls[0].contains("-authenticationKeyID KEY1 -authenticationKeyIssuerID ISSUER1"))
    #expect(sandbox.read("key-seen") == Sandbox.apiKey)
    let keyPath = sandbox.read("key-path").trimmingCharacters(in: .newlines)
    #expect(keyPath.hasSuffix("AuthKey_KEY1.p8"))
    #expect(!FileManager.default.fileExists(atPath: URL(fileURLWithPath: keyPath).deletingLastPathComponent().path))
}

@Test(arguments: [
    (Sandbox.apiKeyConfig, nil, "could not read"),
    (Sandbox.apiKeyConfig, "bm90IGEga2V5", "is not a base64-encoded .p8 key"),
    (#""appStoreConnect": {"keyId": "KEY1"},"#, nil, "needs both keyId and issuerId"),
])
func anUnusableAPIKeyStopsTheDeployBeforeTheBuild(config: String, keychain: String?, error: String) throws {
    let sandbox = try Sandbox(config: config, keychain: keychain)

    #expect(try sandbox.deploy("--no-certs") == 1)
    #expect(sandbox.errors.count == 1 && sandbox.errors[0].contains(error))
    #expect(sandbox.calls.isEmpty)
}

@Test func aFailedBuildInstallsNothing() throws {
    let sandbox = try Sandbox(build: "exit 65")

    #expect(try sandbox.deploy("--no-certs") == 1)
    #expect(sandbox.errors == ["build failed"])
    #expect(sandbox.calls.count == 1)
    #expect(!FileManager.default.fileExists(atPath: sandbox.installed.path))
}

@Test(arguments: [(2, 0, []), (3, 1, ["install failed after 3 attempts"])])
func aDroppedInstallIsTriedThreeTimes(failures: Int, status: Int32, errors: [String]) throws {
    let sandbox = try Sandbox(failedInstalls: failures)

    #expect(try sandbox.deploy("--no-certs", "--no-launch") == status)
    #expect(sandbox.errors == errors)
    #expect(sandbox.calls.filter { $0 == "install" }.count == 3)
}

@Test func theExampleConfigLoads() throws {
    let config = try Config.load(from: repoRoot.appending(path: "config.example.json"))
    #expect(config.apps.map(\.id) == ["trace", "usc"])
}
