import Foundation

public struct DeviceInfo: Sendable, Equatable {
    public enum Transport: Sendable, Equatable {
        case wifi, usb, other(String)

        public init?(rawValue: String?) {
            switch rawValue {
            case nil: return nil
            case "localNetwork": self = .wifi
            case "wired": self = .usb
            case let raw?: self = .other(raw)
            }
        }

        public var label: String {
            switch self {
            case .wifi: "Wi-Fi"
            case .usb: "USB"
            case .other(let raw): raw
            }
        }
    }

    public let name: String
    public let model: String
    public let osVersion: String
    /// nil when the phone is paired but not reachable right now.
    public let transport: Transport?
}

/// The slice of `devicectl list devices --json-output` the app reads.
struct DeviceList: Decodable {
    struct Device: Decodable {
        struct Hardware: Decodable { let udid: String?; let marketingName: String? }
        struct Properties: Decodable { let name: String?; let osVersionNumber: String? }
        struct Connection: Decodable { let transportType: String?; let pairingState: String? }
        let hardwareProperties: Hardware
        let deviceProperties: Properties
        let connectionProperties: Connection
    }

    let devices: [Device]

    func find(udid: String) -> DeviceInfo? {
        guard let device = devices.first(where: { $0.hardwareProperties.udid == udid }) else { return nil }
        return DeviceInfo(
            name: device.deviceProperties.name ?? "",
            model: device.hardwareProperties.marketingName ?? "",
            osVersion: device.deviceProperties.osVersionNumber ?? "",
            transport: device.connectionProperties.pairingState == "paired"
                ? DeviceInfo.Transport(rawValue: device.connectionProperties.transportType) : nil
        )
    }
}

/// The slice of `devicectl device info apps --json-output` the app reads.
struct InstalledAppList: Decodable {
    struct App: Decodable { let version: String? }

    let apps: [App]

    /// The first matching app's version, nil when it is not installed.
    var version: String? {
        apps.first.map { $0.version ?? "?" }
    }
}
