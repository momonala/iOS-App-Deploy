import DeployKit
import Foundation
import Observation

enum Connection: Equatable {
    case checking(lastKnown: DeviceInfo?)
    case connected(DeviceInfo)
    case unreachable(lastKnown: DeviceInfo?)

    var info: DeviceInfo? {
        switch self {
        case .checking(let known), .unreachable(let known): known
        case .connected(let info): info
        }
    }
}

enum WiFiSyncStatus {
    case visible, notVisible, missingTool

    var problem: String? {
        switch self {
        case .visible: nil
        case .notVisible: "Not visible to Wi-Fi sync right now"
        case .missingTool: "Needs pymobiledevice3: uv tool install pymobiledevice3"
        }
    }
}

/// The last good readings, saved because the phone is often out of reach.
struct PhoneReadings: Codable {
    var battery: BatterySnapshot?
    var installedProfiles: Reading<[InstalledProfile]>?
    var crashes: Reading<[CrashReport]>?
}

@MainActor
@Observable
final class PhoneModel {
    private(set) var connection = Connection.checking(lastKnown: nil)
    private(set) var details: PhoneDetails?
    private(set) var lockState: LockState?
    private(set) var wifiSync = WiFiSyncStatus.visible
    private(set) var readings: PhoneReadings

    var device: Config.Device?

    @ObservationIgnored private var isReadingWiFiSync = false
    @ObservationIgnored private var isReadingCrashes = false
    private static let readingsFile = Locations.support.appending(path: "phone.json")

    init() {
        readings = (try? JSON.decode(PhoneReadings.self, from: Data(contentsOf: Self.readingsFile))) ?? PhoneReadings()
    }

    func refreshConnection() async {
        guard let device else { return }
        connection = .checking(lastKnown: connection.info)
        let info = try? await Devicectl(device: device).info()
        connection = if let info, info.transport != nil { .connected(info) } else { .unreachable(lastKnown: info ?? connection.info) }
    }

    func refreshDetails() async {
        guard let device else { return }
        let phone = Devicectl(device: device)
        async let details = try? phone.details()
        async let lockState = try? phone.lockState()
        async let wifiSync: Void = refreshWiFiSync()
        self.details = await details
        self.lockState = await lockState
        await wifiSync
    }

    func refreshWiFiSync() async {
        guard let device, !isReadingWiFiSync else { return }
        guard WiFiSync.isInstalled else {
            wifiSync = .missingTool
            return
        }
        isReadingWiFiSync = true
        defer { isReadingWiFiSync = false }
        let source = WiFiSync(device: device)
        let readAt = Date.now
        async let battery = try? source.battery()
        async let profiles = try? source.installedProfiles()
        let (newBattery, newProfiles) = await (battery, profiles)
        if let newBattery { readings.battery = newBattery }
        if let newProfiles { readings.installedProfiles = Reading(readAt: readAt, value: newProfiles) }
        wifiSync = newBattery != nil && newProfiles != nil ? .visible : .notVisible
        save()
    }

    func refreshCrashes(of processes: Set<String>) async {
        guard let device, !isReadingCrashes else { return }
        isReadingCrashes = true
        defer { isReadingCrashes = false }
        let readAt = Date.now
        guard let crashes = try? await Devicectl(device: device).crashReports(of: processes) else { return }
        readings.crashes = Reading(readAt: readAt, value: crashes)
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Locations.support, withIntermediateDirectories: true)
            try JSON.encode(readings).write(to: Self.readingsFile, options: .atomic)
        } catch {
            logger.error("saving phone readings: \(error.localizedDescription)")
        }
    }
}
