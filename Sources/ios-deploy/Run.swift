import ArgumentParser
import Foundation
import RedeployCore

struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Build an app and install it on a device.",
        discussion: "Builds what is checked out, uncommitted changes included."
    )

    @Argument(help: "App id from the config.") var app: String
    @Option(help: "Build another checkout of the app's repo, such as a git worktree.", completion: .directory) var source: String?
    @Flag(help: "Launch the app after installing it. The device has to be unlocked.") var launch = false
    @Flag(help: "Print a link that installs the app, for a device that isn't nearby. Needs Tailscale.") var remote = false
    @Flag(help: "Build the Debug configuration instead of Release.") var debug = false
    @Flag(help: "Delete the build folder first.") var clean = false
    @OptionGroup var device: DeviceOptions
    @OptionGroup var output: OutputOptions

    func validate() throws {
        if remote, launch { throw ValidationError("A remote deploy can't launch the app") }
    }

    func run() async throws {
        setlinebuf(stdout)
        try await output.reportingFailures {
            let config = try Config.load()
            let app = try config.app(app)
            let device = try config.device(device.id, for: app)
            let options = Deployer.Options(
                source: source.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL },
                configuration: debug ? "Debug" : "Release", clean: clean, launch: launch, remote: remote
            )
            let deploy = Task {
                try await Deployer(config: config).deploy(app, to: device, options) {
                    progress("Waiting for another deploy of \(app.name) to finish")
                } onStep: { run, step in
                    progress("[\(run.number(of: step))/\(run.steps.count)] \(step.title)")
                    if step == .offer, let link = run.link { show(link) }
                }
            }
            let signals = cancelOnSignal(deploy)
            defer { signals.forEach { $0.cancel() } }
            try report(await deploy.value, name: app.name, device: device)
        }
    }

    private func report(_ run: DeployRun, name: String, device: Config.Device) throws {
        if output.json { try printJSON(run) } else { describe(run, name: name, device: device) }
        if run.install == nil { throw ExitCode.failure }
    }

    private func describe(_ run: DeployRun, name: String, device: Config.Device) {
        if let install = run.install, let duration = run.duration {
            let changes = run.source.uncommittedChanges ? " with uncommitted changes" : ""
            let done = run.link == nil ? "Installed" : "\(device.name) downloaded"
            let target = run.link == nil ? " on \(device.name)" : ""
            print("\(done) \(name) \(install.version) (\(run.source.commit)\(changes))\(target) in \(Format.duration(duration))")
            if let problem = install.launchProblem { print("Not launched: \(problem)") }
        } else if let failure = run.failure {
            printError(failure)
            print("log: \(run.log)")
        }
    }

    /// With --json, stdout is kept for the finished run, but the link is needed before that.
    private func show(_ link: String) {
        if output.json { FileHandle.standardError.write(Data("\(link)\n".utf8)) } else { print(link) }
    }

    private func progress(_ line: String) {
        if !output.json { print(line) }
    }

    /// Lets a stopped deploy clean up: the API key file is deleted and the run is saved as interrupted.
    private func cancelOnSignal(_ task: Task<DeployRun, any Error>) -> [any DispatchSourceSignal] {
        [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { task.cancel() }
            source.resume()
            return source
        }
    }
}
