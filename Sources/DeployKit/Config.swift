import Foundation

public struct Config: Decodable, Sendable, Equatable {
    public struct Device: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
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
        /// Ids of the devices the app goes on. Only the default device when left out.
        let devices: [String]?

        public var repoURL: URL {
            URL(fileURLWithPath: (repo as NSString).expandingTildeInPath, isDirectory: true)
        }

        public var projectURL: URL { repoURL.appending(path: project) }

        var productName: String { product ?? scheme }
    }

    /// The first one is the default.
    public let devices: [Device]
    public let appStoreConnect: AppStoreConnect?
    public let apps: [App]

    public var defaultDevice: Device { devices[0] }

    public static func load(from url: URL = Locations.config) throws -> Config {
        do {
            let config = try JSON.decode(Config.self, from: Data(contentsOf: url))
            try config.validate(url)
            return config
        } catch let error as DecodingError {
            throw DeployFailure(kind: .config, message: "Can't read \(url.path): \(error.summary)")
        } catch let failure as DeployFailure {
            throw failure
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

    /// The default device when no id is given.
    public func device(_ id: String?) throws -> Device {
        guard let id else { return defaultDevice }
        guard let device = devices.first(where: { $0.id == id }) else {
            throw DeployFailure(kind: .config, message: "No device '\(id)' in the config. Known: \(devices.map(\.id).joined(separator: ", "))")
        }
        return device
    }

    public func devices(of app: App) -> [Device] {
        devices.filter { app.devices?.contains($0.id) ?? ($0 == defaultDevice) }
    }

    /// A device, checked to be one the app goes on.
    public func device(_ id: String?, for app: App) throws -> Device {
        let device = try device(id)
        guard devices(of: app).contains(device) else {
            throw DeployFailure(
                kind: .config, message: "\(app.name) is not set up for \(device.name)",
                fix: "If it runs there, add \"\(device.id)\" to the app's devices in the config"
            )
        }
        return device
    }

    /// The app's name, with the device's when it isn't the default one.
    public func title(_ app: App, on device: Device) -> String {
        device == defaultDevice ? app.name : "\(app.name) on \(device.name)"
    }

    private func validate(_ url: URL) throws {
        func invalid(_ problem: String) -> DeployFailure {
            DeployFailure(kind: .config, message: "Can't read \(url.path): \(problem)")
        }
        let ids = devices.map(\.id)
        guard !ids.isEmpty else { throw invalid("devices is empty") }
        guard Set(ids).count == ids.count else { throw invalid("two devices have the same id") }
        for app in apps {
            if let unknown = app.devices?.first(where: { !ids.contains($0) }) {
                throw invalid("\(app.id) names an unknown device '\(unknown)'")
            }
        }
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
