import DeployKit
import SwiftUI

struct PhoneDetail: View {
    let phone: PhoneModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: Metrics.columnGap, verticalSpacing: 3) {
                if let details = phone.details {
                    DetailRow("Model") { Text("\(details.model) · \(details.productType) · \(details.hardwareModel)") }
                    if let bytes = details.storageBytes {
                        DetailRow("Storage", nested: true) { Text(bytes.formatted(.byteCount(style: .decimal))) }
                    }
                    DetailRow("Serial", nested: true) { MonoText(details.serial) }
                    DetailRow("UDID", nested: true) { MonoText(details.udid) }
                    DetailRow("ECID", nested: true) { MonoText(details.ecid) }
                    DetailRow("iOS") { Text("\(details.osVersion) (\(details.osBuild))") }
                    DetailRow("Developer", nested: true) {
                        Text("Mode \(details.developerModeEnabled ? "on" : "off") · disk image \(details.diskImageServicesAvailable ? "ready" : "unavailable")")
                            .foregroundStyle(details.developerModeEnabled ? .primary : Color.red)
                    }
                } else {
                    DetailRow("Details") { Text("Reading…").foregroundStyle(.secondary) }
                }
                if let lock = phone.lockState {
                    DetailRow("Lock") {
                        Text(lock.unlockedSinceBoot ? (lock.passcodeRequired ? "Locked" : "Unlocked") : "Not unlocked since boot")
                            .foregroundStyle(lock.unlockedSinceBoot ? .primary : Color.red)
                    }
                }
                if let details = phone.details {
                    DetailRow("Connection") { Text(connectionText(details)) }
                }
                batteryRows
            }
            .font(.system(size: Metrics.small))
            .monospacedDigit()
            .textSelection(.enabled)

            if let url = phone.details?.devicesURL {
                Button("Open in Xcode Devices") { NSWorkspace.shared.open(url) }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, Metrics.outer)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var batteryRows: some View {
        if let battery = phone.readings.battery {
            DetailRow("Battery") {
                Text(chargeText(battery))
            }
            DetailRow("Health", nested: true) {
                Text("\(battery.healthPercent)% · \(battery.cycleCount.formatted()) cycles")
                    .foregroundStyle(battery.healthPercent < 80 ? Color.orange : .primary)
            }
            DetailRow("Temperature", nested: true) {
                Text(battery.temperatureCelsius.formatted(.number.precision(.fractionLength(1))) + " °C")
            }
            DetailRow("Read", nested: true) {
                Text(Format.relativeDateTime(battery.readAt) + (phone.wifiSync.problem == nil ? "" : " · not visible now"))
                    .foregroundStyle(.secondary)
            }
        } else {
            DetailRow("Battery") { Text(phone.wifiSync.problem ?? "Reading…").foregroundStyle(.secondary) }
        }
    }

    private func chargeText(_ battery: BatterySnapshot) -> String {
        guard battery.isCharging || battery.chargerWatts != nil else { return "\(battery.chargePercent)%" }
        let charger = battery.chargerWatts.map { " (\($0) W)" } ?? ""
        return "\(battery.chargePercent)%, \(battery.isCharging ? "charging" : "plugged in")\(charger)"
    }

    private func connectionText(_ details: PhoneDetails) -> String {
        var parts = [details.transport?.label ?? "Not connected"]
        if let tunnel = details.tunnelState { parts.append("tunnel \(tunnel)") }
        if details.transport == nil, let seen = details.lastConnection { parts.append("seen \(Format.relativeDateTime(seen))") }
        return parts.joined(separator: " · ")
    }
}
