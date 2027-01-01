import Foundation

public struct DeployFailure: Error, Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case config, project, missingTool, timedOut, interrupted, neverDeployed, unexpected
        case phoneUnreachable, installFailed, tailscale
        case keychainLocked, noAppleAccount, signing
        case build
    }

    public struct Issue: Codable, Sendable, Equatable {
        public let file: String?
        public let line: Int?
        public let message: String

        public var text: String {
            [file.map { ($0 as NSString).lastPathComponent }, line.map(String.init), message].compactMap { $0 }.joined(separator: ":")
        }
    }

    public let kind: Kind
    public let message: String
    public let fix: String?
    public let issues: [Issue]

    public init(kind: Kind, message: String, fix: String? = nil, issues: [Issue] = []) {
        self.kind = kind
        self.message = message
        self.fix = fix
        self.issues = issues
    }

    public init(_ error: any Error) {
        self = switch error {
        case let failure as DeployFailure: failure
        case is CancellationError: .interrupted
        default: DeployFailure(kind: .unexpected, message: error.localizedDescription)
        }
    }

    static let interrupted = DeployFailure(kind: .interrupted, message: "The deploy was interrupted")

    public static func neverDeployed(_ app: Config.App) -> DeployFailure {
        DeployFailure(kind: .neverDeployed, message: "\(app.name) has never been deployed")
    }

    static let keychainLocked = DeployFailure(
        kind: .keychainLocked, message: "The login keychain is locked, so the app can't be signed",
        fix: "Run it in the Mac's own session, or first: security unlock-keychain ~/Library/Keychains/login.keychain-db"
    )
}
