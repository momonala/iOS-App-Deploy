import Foundation

public struct Signing: Sendable {
    static let keychainService = "app-store-connect-key"

    let account: Config.AppStoreConnect?

    public init(account: Config.AppStoreConnect?) { self.account = account }

    /// macOS unlocks the login keychain only in the Mac's own session, so over SSH a build would fail
    /// halfway through with a misleading error.
    public static func requireUnlockedKeychain() async throws {
        let keychain = URL.homeDirectory.appending(path: "Library/Keychains/login.keychain-db")
        guard try await Shell.run("security", ["show-keychain-info", keychain.path]).succeeded else {
            throw DeployFailure.keychainLocked
        }
    }

    /// Xcode reuses a profile for as long as it is valid, so one that is about to expire has to be
    /// removed to be renewed. Apps without a profile of their own share the wildcard one.
    /// Only safe with an API key: without an account to renew it, the build would lose a working profile.
    static func removeExpiringProfiles(for bundleId: String, in directory: URL = Locations.xcodeProfiles, now: Date = .now) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            guard let profile = try? ProvisioningProfile(contentsOf: file), Expiry.isNear(profile.expirationDate, now: now) else { continue }
            let id = profile.bundleId
            if id == bundleId || id.hasPrefix("\(bundleId).") || id == "*" { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Hands `build` the arguments that sign it in to Apple. xcodebuild only takes the key as a file, so
    /// it leaves the Keychain for the length of the build.
    func withAccount<T>(for bundleId: String, _ build: ([String]) async throws -> T) async throws -> T {
        guard let account else { return try await build([]) }
        let key = try await apiKey()
        Self.removeExpiringProfiles(for: bundleId)
        let directory = FileManager.default.temporaryDirectory.appending(path: "ios-deploy-key-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "AuthKey_\(account.keyId).p8")
        try key.write(to: file)
        return try await build([
            "-authenticationKeyPath", file.path,
            "-authenticationKeyID", account.keyId,
            "-authenticationKeyIssuerID", account.issuerId,
        ])
    }

    /// Stored base64-encoded, because a multi-line secret doesn't read back from the Keychain as text.
    @discardableResult
    public func apiKey() async throws -> Data {
        let output = try await Shell.run("security", ["find-generic-password", "-s", Self.keychainService, "-w"])
        guard output.succeeded else {
            throw DeployFailure(kind: .noAppleAccount, message: "Could not read '\(Self.keychainService)' from the Keychain")
        }
        guard let key = Data(base64Encoded: output.stdout.trimmed), key.range(of: Data("BEGIN PRIVATE KEY".utf8)) != nil else {
            throw DeployFailure(kind: .noAppleAccount, message: "'\(Self.keychainService)' in the Keychain is not a base64-encoded .p8 key")
        }
        return key
    }
}
