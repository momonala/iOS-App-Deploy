import Foundation

public struct Deployer: Sendable {
    public struct Options: Sendable {
        /// A checkout to build instead of the configured repo, such as a git worktree.
        let source: URL?
        let configuration: String
        let clean: Bool
        let launch: Bool

        public init(source: URL?, configuration: String, clean: Bool, launch: Bool) {
            self.source = source
            self.configuration = configuration
            self.clean = clean
            self.launch = launch
        }
    }

    private let config: Config
    private let store = RunStore()
    private let phone: Devicectl

    public init(config: Config) {
        self.config = config
        phone = Devicectl(device: config.device)
    }

    /// Returns the finished run, failed or not. Throws only when the deploy could not start.
    public func deploy(
        _ app: Config.App, _ options: Options, onWait: () -> Void, onStep: (DeployRun, DeployRun.Step) -> Void
    ) async throws -> DeployRun {
        let checkout = options.source ?? app.repoURL
        if options.source != nil {
            try await SourceRepo(url: app.repoURL).requireSameRepo(as: SourceRepo(url: checkout))
        }
        let lock = try await store.lock(app.id, onWait: onWait)
        defer { withExtendedLifetime(lock) {} }

        let startedAt = Date.now
        var step = DeployRun.Step.findPhone
        var run = DeployRun(
            app: app.id, startedAt: startedAt, source: try await SourceRepo(url: checkout).snapshot(),
            configuration: options.configuration, launches: options.launch,
            log: try store.newLog(for: app.id, at: startedAt).path, state: .running(step: step)
        )
        func enter(_ next: DeployRun.Step) throws {
            step = next
            run.state = .running(step: step)
            try store.save(run)
            onStep(run, step)
        }

        do {
            try enter(.findPhone)
            try await phone.requireReachable()

            try enter(.build)
            let product = try await build(app, checkout: checkout, options: options, run: run)

            try enter(.install)
            try await phone.install(product.url, log: run.logURL)
            let installedAt = Date.now

            var launchProblem: String?
            if options.launch {
                try enter(.launch)
                launchProblem = await phone.launchProblem(app.bundleId, log: run.logURL)
            }
            run.state = .installed(install: try product.install(at: installedAt, launchProblem: launchProblem, icon: run.iconURL))
        } catch {
            let failure = DeployFailure(error)
            try store.append(failure.message, toLogOf: run)
            run.state = .failed(step: step, at: .now, failure: failure)
        }
        try store.save(run)
        try store.prune(app.id)
        return run
    }

    private func build(_ app: Config.App, checkout: URL, options: Options, run: DeployRun) async throws -> BuiltApp {
        let xcodebuild = Xcodebuild(app: app, checkout: checkout, configuration: options.configuration, log: run.logURL)
        try await Signing.requireUnlockedKeychain()
        try await xcodebuild.generateProject()
        if options.clean { try xcodebuild.clean() }
        return try await Signing(account: config.appStoreConnect).withAccount(for: app.bundleId) { account in
            try await xcodebuild.build(number: run.source.commitCount, account: account)
        }
    }
}
