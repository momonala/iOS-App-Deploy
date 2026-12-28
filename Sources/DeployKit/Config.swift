import Foundation

public struct Config: Decodable, Sendable, Equatable {
    public struct Device: Decodable, Sendable, Equatable {
        public let name: String
        public let udid: String
    }

    public struct AppStoreConnect: Decodable, Sendable, Equatable {
        public let keyId: String
        public let issuerId: String
    }

    public struct App: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let repo: String
        public let project: String
        public let scheme: String
        public let bundleId: String
        let product: String?
        let buildAction: String?
        let buildSettings: [String: String]?

        public var repoURL: URL {
            URL(fileURLWithPath: (repo as NSString).expandingTildeInPath, isDirectory: true)
        }

        public var projectURL: URL { repoURL.appending(path: project) }

        var productName: String { product ?? scheme }
    }

    public let device: Device
    public let appStoreConnect: AppStoreConnect?
    public let apps: [App]

    public static func load(from url: URL = Locations.config) throws -> Config {
        do {
            return try JSON.decode(Config.self, from: Data(contentsOf: url))
        } catch let error as DecodingError {
            throw DeployFailure(kind: .config, message: "Can't read \(url.path): \(error.summary)")
        } catch {
            throw DeployFailure(kind: .config, message: "Can't read \(url.path): \(error.localizedDescription)")
        }
    }

    public func app(_ id: String) throws -> App {
        guard let app = apps.first(where: { $0.id == id }) else {
            throw DeployFailure(kind: .config, message: "No app '\(id)' in the config. Known: \(apps.map(\.id).joined(separator: ", "))")
        }
        return app
    }
}

private extension DecodingError {
    /// `localizedDescription` never names the field.
    var summary: String {
        switch self {
        case .keyNotFound(let key, let context): "missing \(path(context.codingPath + [key]))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context): "wrong type for \(path(context.codingPath))"
        case .dataCorrupted(let context): context.debugDescription
        @unknown default: localizedDescription
        }
    }

    private func path(_ keys: [CodingKey]) -> String { keys.map(\.stringValue).joined(separator: ".") }
}
