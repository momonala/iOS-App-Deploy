import AppKit
import DeployKit
import Observation

@MainActor
@Observable
final class AppModel {
    let phone = PhoneModel()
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
    private(set) var onPhone: [String: OnPhone] = [:]
    private(set) var skipped = Set(UserDefaults.standard.stringArray(forKey: "skippedApps") ?? []) {
        didSet { UserDefaults.standard.set(skipped.sorted(), forKey: "skippedApps") }
    }
    private(set) var lastRefresh = UserDefaults.standard.object(forKey: "lastRefresh") as? Date {
        didSet { UserDefaults.standard.set(lastRefresh, forKey: "lastRefresh") }
    }

    @ObservationIgnored private let store = RunStore()
    @ObservationIgnored private lazy var notifier = Notifier()
    @ObservationIgnored private var watcher: RunWatcher?

    var deviceName: String { config?.device.name ?? "Phone" }
    var activeApps: [AppStatus] { apps.filter { !$0.skipped } }
    var isDeploying: Bool { apps.contains(where: \.phase.isDeploying) }
    var failedCount: Int { activeApps.count(where: \.phase.isFailed) }

    var apps: [AppStatus] { (config?.apps ?? []).map(status) }

    var menuBarSymbol: String {
        if isDeploying { return "iphone.and.arrow.forward" }
        let isExpiring = activeApps.contains { $0.validity.map { Expiry.isNear($0.end) } ?? false }
        return configError != nil || failedCount > 0 || isExpiring ? "iphone.badge.exclamationmark" : "iphone"
    }

    // MARK: - Lifecycle

    func start() {
        notifier.onRetry = { [weak self] id in Task { await self?.deploy(id) } }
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
            phone.device = config.device
            config.apps.forEach(reloadRuns)
        } catch {
            configError = DeployFailure(error).message
        }
    }

    private func reloadRuns(_ app: Config.App) {
        let before = history[app.id]
        let now = RunHistory(store.runs(of: app.id))
        history[app.id] = now
        guard let before, now.runs != before.runs else { return }
        starting[app.id] = nil
        for run in now.runs where !run.isRunning && !before.runs.contains(run) { deployFinished(app, run) }
    }

    private func deployFinished(_ app: Config.App, _ run: DeployRun) {
        notifier.post(run, of: app, icon: history[app.id]?.lastInstall?.iconURL)
        guard run.install != nil else { return }
        Task { await refreshOnPhone(app.id) }
        Task { await refreshPendingChanges(app) }
    }

    private func status(_ app: Config.App) -> AppStatus {
        let history = history[app.id]
        let profiles = phone.readings.installedProfiles?.value
        return AppStatus(
            config: app,
            lastRun: history?.last,
            lastInstall: history?.lastInstall,
            icon: history?.icon,
            phase: phase(app.id, history?.last),
            skipped: skipped.contains(app.id),
            pending: pending[app.id],
            onPhone: onPhone[app.id] ?? .checking,
            phoneProfile: profiles?.newest(for: app.bundleId, signedWith: history?.lastInstall?.install?.profile.uuid),
            extensionProfiles: profiles?.newestExtensions(of: app.bundleId) ?? [],
            crashes: phone.readings.crashes?.value.filter { history?.lastInstall?.install?.executables.contains($0.process) == true } ?? []
        )
    }

    private func phase(_ id: String, _ run: DeployRun?) -> Phase {
        if let run, case .running(let step) = run.state {
            return .deploying(step: run.number(of: step), total: run.steps.count, title: step.title, startedAt: run.startedAt)
        }
        if let startedAt = starting[id] { return .deploying(step: 0, total: 1, title: "Starting", startedAt: startedAt) }
        if let run, case .failed(_, let at, let failure) = run.state { return .failed(message: failure.message, at: at) }
        return .idle
    }

    func refreshForDisplay() {
        reload()
        Task { launchAtLogin = await LoginItem.isEnabled() }
        Task { await refreshPendingChanges() }
        guard !isRefreshing else { return }
        Task { await phone.refreshConnection() }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        reload()
        async let connection: Void = phone.refreshConnection()
        async let wifiSync: Void = phone.refreshWiFiSync()
        async let crashes: Void = refreshCrashes()
        _ = await (connection, wifiSync, crashes)
        lastRefresh = .now
    }

    func refreshCrashes() async {
        await phone.refreshCrashes(of: history.values.reduce(into: []) { $0.formUnion($1.lastInstall?.install?.executables ?? []) })
    }

    private func refreshPendingChanges() async {
        await withTaskGroup(of: Void.self) { group in
            for app in config?.apps ?? [] { group.addTask { await self.refreshPendingChanges(app) } }
        }
    }

    private func refreshPendingChanges(_ app: Config.App) async {
        guard let commit = history[app.id]?.lastInstall?.source.commit else { return }
        let changes = try? await SourceRepo(url: app.repoURL).pendingChanges(since: commit)
        guard history[app.id]?.lastInstall?.source.commit == commit else { return }
        pending[app.id] = changes
    }

    func refreshOnPhone(_ id: String) async {
        guard let config, let app = try? config.app(id) else { return }
        if case .installed = onPhone[id] {} else { onPhone[id] = .checking }
        do {
            let version = try await Devicectl(device: config.device).version(of: app.bundleId)
            onPhone[id] = version.map(OnPhone.installed) ?? .notInstalled
        } catch {
            onPhone[id] = .unavailable
        }
    }

    // MARK: - Deploying

    func deployAll() async {
        guard !isDeploying else { return }
        reload()
        await withTaskGroup(of: Void.self) { group in
            for id in activeApps.map(\.id) { group.addTask { await self.deploy(id) } }
        }
    }

    /// Runs the same command as a terminal would. Its progress comes back through the run files.
    func deploy(_ id: String) async {
        guard let app = try? config?.app(id), starting[id] == nil else { return }
        starting[id] = .now
        defer { starting[id] = nil }
        do {
            let tool = Bundle.main.bundleURL.appending(path: "Contents/MacOS/ios-deploy")
            let output = try await Shell.run(tool.path, ["run", id, "--json"], timeout: .seconds(60 * 60))
            if let notStarted = try? JSON.decode(NotStarted.self, from: Data(output.stdout.utf8)) { throw notStarted.failure }
        } catch {
            notifier.postNotStarted(app, DeployFailure(error))
        }
    }

    // MARK: - Actions

    func setSkipped(_ id: String, _ isSkipped: Bool) {
        if isSkipped { skipped.insert(id) } else { skipped.remove(id) }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LoginItem.set(enabled)
        Task { launchAtLogin = await LoginItem.isEnabled() }
    }

    func openLatestCrash(_ app: AppStatus) async {
        guard let config, let crash = app.crashes.first else { return }
        pullingCrash = app.id
        defer { pullingCrash = nil }
        crashCopyErrors[app.id] = nil
        do {
            NSWorkspace.shared.open(try await Devicectl(device: config.device).copy(crash))
        } catch {
            crashCopyErrors[app.id] = DeployFailure(error).message
        }
    }

    func openConfig() { NSWorkspace.shared.open(Locations.config) }
    func openLogsFolder() { NSWorkspace.shared.open(Locations.runs) }
}
