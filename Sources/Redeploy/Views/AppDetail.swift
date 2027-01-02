import RedeployCore
import SwiftUI

struct AppDetail: View {
    let app: AppStatus
    let device: DeviceModel
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: Metrics.columnGap, verticalSpacing: 3) {
                if case .failed(let message, _) = app.phase {
                    DetailRow("Error") { Text(message).foregroundStyle(.red) }
                }
                if let run = app.lastInstall, let install = run.install {
                    DetailRow("Last deploy") {
                        TimelineView(.everyMinute) { context in
                            Text("\(Format.dateTime(install.at)) · \(Format.ago(since: install.at, now: context.date))")
                        }
                    }
                    DetailRow("Source", nested: true) {
                        HStack(spacing: 0) {
                            MonoText(run.source.commit)
                            Text(" on \(run.source.branch), \(run.source.uncommittedChanges ? "uncommitted changes" : "clean")")
                        }
                    }
                    DetailRow("Commit", nested: true) { Text(run.source.subject).lineLimit(1).help(run.source.subject) }
                } else {
                    DetailRow("Last deploy") { Text("Not recorded yet").foregroundStyle(.secondary) }
                }
                DetailRow("Bundle ID") { MonoText(app.config.bundleId) }
                if let profile = app.install?.profile {
                    DetailRow("Profile") { MonoText(profile.uuid) }
                    DetailRow("Signed", nested: true) { Text("\(Format.dateTime(profile.creationDate)) · team \(profile.teamID)") }
                }
                if let installed = device.readings.installedProfiles {
                    DetailRow("On device", nested: app.install != nil) {
                        Text(deviceProfileText(installed.readAt))
                            .foregroundStyle(app.deviceProfile == nil ? Color.orange : .primary)
                    }
                    ForEach(app.extensionProfiles, id: \.bundleId) { profile in
                        DetailRow(extensionName(profile.bundleId), nested: true) {
                            Text("Expires \(Format.dateTime(profile.expirationDate))")
                        }
                    }
                }
                if let pending = app.pending {
                    DetailRow("Not deployed") { Text(pending.detail) }
                    DetailRow("Latest", nested: true) {
                        Text(pending.latestSubject).lineLimit(1).help(pending.latestSubject)
                    }
                }
                DetailRow("Installed") { Text(installedText) }
                if let crashes = device.readings.crashes {
                    DetailRow("Crashes") {
                        Text(crashText)
                            .foregroundStyle(crashedSinceDeploy ? Color.orange : .primary)
                    }
                    if !Calendar.current.isDateInToday(crashes.readAt) {
                        DetailRow("Read", nested: true) {
                            Text(Format.relativeDateTime(crashes.readAt)).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    DetailRow("Crashes") { Text("Reading…").foregroundStyle(.secondary) }
                }
            }
            .font(.system(size: Metrics.small))
            .textSelection(.enabled)

            HStack(spacing: 8) {
                Button(app.phase.isFailed ? "Retry" : "Deploy Now") { Task { await model.deploy(app.target) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isDeploying)
                Button("Open Log") { if let run = app.lastRun { NSWorkspace.shared.open(run.logURL) } }
                    .disabled(app.lastRun == nil)
                Button("Xcode") { NSWorkspace.shared.open(app.config.projectURL) }
                    .help("Open in Xcode")
                if !app.crashes.isEmpty {
                    Button(model.pullingCrash == app.id ? "Pulling…" : "Open Latest Crash") {
                        Task { await model.openLatestCrash(app) }
                    }
                    .disabled(model.pullingCrash != nil)
                    .help(app.crashes[0].fileName)
                }
            }
            .controlSize(.small)
            if let error = model.crashCopyErrors[app.id] {
                Text(error)
                    .font(.system(size: Metrics.small))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, Metrics.outer)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var crashedSinceDeploy: Bool {
        guard let newest = app.crashes.first, let deployed = app.install?.at else { return false }
        return newest.date > deployed
    }

    private var crashText: String {
        guard let newest = app.crashes.first else { return "None on device" }
        let since = crashedSinceDeploy ? ", since deploy" : ""
        return "\(app.crashes.count) · newest \(Format.relativeDateTime(newest.date))\(since)"
    }

    private func deviceProfileText(_ readAt: Date) -> String {
        guard let found = app.deviceProfile else { return "No profile for this app" }
        if let profile = app.install?.profile, profile.uuid.caseInsensitiveCompare(found.uuid) == .orderedSame {
            return "Same profile"
        }
        if let installed = app.install?.at, readAt < installed {
            return "Not read since last deploy"
        }
        return "Different, expires \(Format.dateTime(found.expirationDate))"
    }

    private func extensionName(_ bundleId: String) -> String {
        String(bundleId.dropFirst(app.config.bundleId.count + 1))
    }

    private var installedText: String {
        switch app.onDevice {
        case .installed(let version): version
        case .checking: "Checking…"
        case .notInstalled: "Not installed"
        case .unavailable: "Device not reachable"
        }
    }
}
