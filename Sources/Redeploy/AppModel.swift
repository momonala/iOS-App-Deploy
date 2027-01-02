import AppKit
import Observation
import RedeployCore

@MainActor
@Observable
final class AppModel {
    private(set) var devices: [DeviceModel] = []
    private(set) var config: Config?
    private(set) var configError: String?
    private(set) var isRefreshing = false
    private(set) var launchAtLogin = false
    private(set) var pullingCrash: String?
    private(set) var crashCopyErrors: [String: String] = [:]

    private(set) var history: [String: RunHistory] = [:]
    /// Deploys started here that have not saved a run yet.
    private(set) var starting: [String: Date] = [:]
    private(set) var pending: [String: PendingChanges] = [:]
    private(set) var onDevice: [String: OnDevice] = [:]
    private(set) var skipped = Set(UserDefaults.standard.stringArray(forKey: "skippedApps") ?? []) {
        didSet { UserDefaults.standard.set(skipped.sorted(), forKey: "skippedApps") }
    }
    private(set) var lastRefresh = UserDefaults.standard.object(forKey: "lastRefresh") as? Date {
        didSet { UserDefaults.standard.set(lastRefresh, forKey: "lastRefresh") }
    }

    @ObservationIgnored private let store = RunStore()
    @ObservationIgnored private lazy var notifier = Notifier()
    @ObservationIgnored private var watcher: RunWatcher?

    var activeApps: [AppStatus] { apps.filter { !$0.skipped } }
    var isDeploying: Bool { apps.contains(where: \.phase.isDeploying) }
    var failedCount: Int { activeApps.count(where: \.phase.isFailed) }

    var apps: [AppStatus] { devices.flatMap { apps(on: $0) } }

    func apps(on device: DeviceModel) -> [AppStatus] {
        guard let config else { return [] }
        return config.apps.filter { config.devices(of: $0).contains(device.device) }.map { status($0, on: device) }
    }

    private func target(_ app: Config.App, _ device: Config.Device) -> Target {
        Target(appID: app.id, deviceID: device.id, isDefaultDevice: device == config?.defaultDevice)
    }

    var menuBarSymbol: String {
        if isDeploying { return "iphone.and.arrow.forward" }
        let isExpiring = activeApps.contains { $0.validity.map { Expiry.isNear($0.end) } ?? false }
        return configError != nil || failedCount > 0 || isExpiring ? "iphone.badge.exclamationmark" : "iphone"
    }

    // MARK: - Lifecycle

    func start() {
        notifier.onRetry = { [weak self] target in Task { await self?.deploy(target) } }
        notifier.setUp()
        LoginItem.registerOnFirstRun()
        reload()
        watcher = RunWatcher { [weak self] in self?.reload() }
        Task { await refresh() }
    }

    // MARK: - Reading

    private func reload() {
        do {
            let config = try Config.load()
            self.config = config
            configError = nil
            devices = config.devices.map { device in devices.first { $0.device == device } ?? DeviceModel(device) }
            config.apps.forEach { reloadRuns($0, of: config) }
        } catch {
            configError = DeployFailure(error).message
        }
    }

    private func reloadRuns(_ app: Config.App, of config: Config) {
        let runs = store.runs(of: app.id)
        for device in config.devices(of: app) {
            let target = target(app, device)
            let before = history[target.key]
            let now = RunHistory(runs.on(device, of: config))
            history[target.key] = now
            guard let before, now.runs != before.runs else { continue }
            starting[target.key] = nil
            for run in now.runs where !run.isRunning && !before.runs.contains(run) { deployFinished(target, run) }
        }
    }

    private func deployFinished(_ target: Target, _ run: DeployRun) {
        guard let config, let app = try? config.app(target.appID), let device = try? config.device(target.deviceID) else { return }
        notifier.post(run, of: config.title(app, on: device), target: target, icon: history[target.key]?.lastInstall?.iconURL)
        guard run.install != nil else { return }
        Task { await refreshInstalled(target) }
        Task { await refreshPendingChanges(target) }
    }

    private func status(_ app: Config.App, on device: DeviceModel) -> AppStatus {
        let target = target(app, device.device)
        let history = history[target.key]
        let profiles = device.readings.installedProfiles?.value
        return AppStatus(
            target: target,
            config: app,
            device: device.device,
            lastRun: history?.last,
            lastInstall: history?.lastInstall,
            icon: history?.icon,
            phase: phase(target.key, history?.last),
            skipped: skipped.contains(target.key),
            pending: pending[target.key],
            onDevice: onDevice[target.key] ?? .checking,
            deviceProfile: profiles?.newest(for: app.bundleId, signedWith: history?.lastInstall?.install?.profile.uuid),
            extensionProfiles: profiles?.newestExtensions(of: app.bundleId) ?? [],
            crashes: device.readings.crashes?.value.filter { history?.lastInstall?.install?.executables.contains($0.process) == true } ?? []
        )
    }

    private func phase(_ key: String, _ run: DeployRun?) -> Phase {
        if let run, case .running(let step) = run.state {
            return .deploying(step: run.number(of: step), total: run.steps.count, title: step.title, startedAt: run.startedAt)
        }
        if let startedAt = starting[key] { return .deploying(step: 0, total: 1, title: "Starting", startedAt: startedAt) }
        if let run, case .failed(_, let at, let failure) = run.state { return .failed(message: failure.message, at: at) }
        return .idle
    }

    func refreshForDisplay() {
        reload()
        Task { launchAtLogin = await LoginItem.isEnabled() }
        Task { await refreshPendingChanges() }
        guard !isRefreshing else { return }
        for device in devices { Task { await device.refreshConnection() } }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        reload()
        await withTaskGroup(of: Void.self) { group in
            for device in devices {
                group.addTask { await device.refreshConnection() }
                group.addTask { await device.refreshWiFiSync() }
                group.addTask { await self.refreshCrashes(on: device) }
            }
        }
        lastRefresh = .now
    }

    func refreshCrashes(on device: DeviceModel) async {
        let processes: Set<String> = apps(on: device).reduce(into: []) { $0.formUnion($1.install?.executables ?? []) }
        await device.refreshCrashes(of: processes)
    }

    private func refreshPendingChanges() async {
        await withTaskGroup(of: Void.self) { group in
            for target in apps.map(\.target) { group.addTask { await self.refreshPendingChanges(target) } }
        }
    }

    private func refreshPendingChanges(_ target: Target) async {
        let key = target.key
        guard let app = try? config?.app(target.appID), let commit = history[key]?.lastInstall?.source.commit else { return }
        let changes = try? await SourceRepo(url: app.repoURL).pendingChanges(since: commit)
        guard history[key]?.lastInstall?.source.commit == commit else { return }
        pending[key] = changes
    }

    func refreshInstalled(_ target: Target) async {
        guard let config, let app = try? config.app(target.appID), let device = try? config.device(target.deviceID) else { return }
        let key = target.key
        if case .installed = onDevice[key] {} else { onDevice[key] = .checking }
        do {
            let version = try await Devicectl(device: device).version(of: app.bundleId)
            onDevice[key] = version.map(OnDevice.installed) ?? .notInstalled
        } catch {
            onDevice[key] = .unavailable
        }
    }

    // MARK: - Deploying

    func deployAll() async {
        guard !isDeploying else { return }
        reload()
        await withTaskGroup(of: Void.self) { group in
            for target in activeApps.map(\.target) { group.addTask { await self.deploy(target) } }
        }
    }

    /// Runs the same command as a terminal would. Its progress comes back through the run files.
    func deploy(_ target: Target) async {
        let key = target.key
        guard let config, let app = try? config.app(target.appID), let device = try? config.device(target.deviceID),
              starting[key] == nil
        else { return }
        starting[key] = .now
        defer { starting[key] = nil }
        do {
            let tool = Bundle.main.bundleURL.appending(path: "Contents/MacOS/ios-deploy")
            let output = try await Shell.run(tool.path, ["run", app.id, "--device", device.id, "--json"], timeout: .seconds(60 * 60))
            if let notStarted = try? JSON.decode(NotStarted.self, from: Data(output.stdout.utf8)) { throw notStarted.failure }
        } catch {
            notifier.postNotStarted(config.title(app, on: device), target: target, DeployFailure(error))
        }
    }

    // MARK: - Actions

    func setSkipped(_ key: String, _ isSkipped: Bool) {
        if isSkipped { skipped.insert(key) } else { skipped.remove(key) }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LoginItem.set(enabled)
        Task { launchAtLogin = await LoginItem.isEnabled() }
    }

    func openLatestCrash(_ app: AppStatus) async {
        guard let crash = app.crashes.first else { return }
        pullingCrash = app.id
        defer { pullingCrash = nil }
        crashCopyErrors[app.id] = nil
        do {
            NSWorkspace.shared.open(try await Devicectl(device: app.device).copy(crash))
        } catch {
            crashCopyErrors[app.id] = DeployFailure(error).message
        }
    }

    func openConfig() { NSWorkspace.shared.open(Locations.config) }
    func openLogsFolder() { NSWorkspace.shared.open(Locations.runs) }
}
