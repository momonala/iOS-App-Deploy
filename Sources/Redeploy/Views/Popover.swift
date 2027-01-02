import RedeployCore
import SwiftUI

struct Popover: View {
    let model: AppModel
    @State private var expandedOverride: [String: Bool] = [:]
    @State private var expandedDevices: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let error = model.configError {
                Text(error)
                    .font(.system(size: Metrics.small))
                    .foregroundStyle(.red)
                    .padding(.horizontal, Metrics.outer)
                    .padding(.bottom, 4)
            }
            ForEach(model.devices) { device in
                deviceRow(device)
                ForEach(model.apps(on: device)) { app in
                    appRow(app, on: device)
                }
                Divider().padding(.horizontal, Metrics.outer).padding(.vertical, 4)
            }
            footer
        }
        .padding(Metrics.outer)
        .frame(width: Metrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(WindowHeightFitter())
        // MenuBarExtra keeps its window alive between openings, so onAppear does not fire on reopen.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.refreshForDisplay()
        }
    }

    private var header: some View {
        HStack {
            Text("iOS App Deploy").font(.system(size: 13, weight: .semibold))
            Spacer()
            Button(deployLabel) { Task { await model.deployAll() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(model.isDeploying || model.activeApps.isEmpty)
            if model.isRefreshing {
                ProgressView().controlSize(.small).frame(width: 24, height: 24)
            } else {
                Button { Task { await model.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }
            Menu {
                Toggle("Launch at Login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Button("Edit Config…") { model.openConfig() }
                Button("Open Logs Folder") { model.openLogsFolder() }
                Divider()
                Button("Quit iOS App Deploy") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, Metrics.outer)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private var deployLabel: String {
        let count = model.activeApps.count
        return count == model.apps.count ? "Deploy All" : "Deploy \(count)"
    }

    @ViewBuilder
    private func deviceRow(_ device: DeviceModel) -> some View {
        let expanded = expandedDevices.contains(device.id)
        DeviceRow(connection: device.connection, name: device.device.name, udid: device.device.udid, expanded: expanded)
            .modifier(ExpandableRow(expanded: expanded) { expandedDevices.formSymmetricDifference([device.id]) })
        if expanded {
            DeviceDetail(device: device)
                .task { await device.refreshDetails() }
        }
    }

    @ViewBuilder
    private func appRow(_ app: AppStatus, on device: DeviceModel) -> some View {
        let expanded = expandedOverride[app.id] ?? app.phase.isFailed
        AppRow(app: app, expanded: expanded) {
            model.setSkipped(app.id, !app.skipped)
        }
            .modifier(ExpandableRow(expanded: expanded) { expandedOverride[app.id] = !expanded })
            .contextMenu {
                Button("Open in Xcode") { NSWorkspace.shared.open(app.config.projectURL) }
                Button("Copy Bundle ID") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(app.config.bundleId, forType: .string)
                }
            }
        if expanded {
            AppDetail(app: app, device: device, model: model)
                .task(id: app.id) { [target = app.target] in
                    async let installed: Void = model.refreshInstalled(target)
                    async let crashes: Void = model.refreshCrashes(on: device)
                    await device.refreshWiFiSync()
                    _ = await (installed, crashes)
                }
        }
    }

    private var footer: some View {
        HStack {
            Text(footerStatus)
            Spacer()
            Text("\(BuildInfo.version) · \(BuildInfo.commit)").textSelection(.enabled)
        }
        .font(.system(size: Metrics.small))
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.horizontal, Metrics.outer)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private var footerStatus: String {
        if model.isDeploying { return "Deploying…" }
        if model.isRefreshing { return "Refreshing…" }
        guard let last = model.preferences.lastRefresh else { return "Not updated yet" }
        let failed = model.failedCount
        return "Updated \(Format.relativeDateTime(last))" + (failed > 0 ? " · \(failed) failed" : "")
    }
}
