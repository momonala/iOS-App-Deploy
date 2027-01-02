import Foundation

/// One deploy, saved as run.json at every step so that anyone can follow it.
public struct DeployRun: Codable, Sendable, Equatable {
    public enum Step: String, Codable, Sendable {
        case findPhone, build, install, launch, offer

        public var title: String {
            switch self {
            case .findPhone: "Finding the device"
            case .build: "Building"
            case .install: "Installing"
            case .launch: "Launching"
            case .offer: "Waiting for the device to download it"
            }
        }
    }

    public struct Install: Codable, Sendable, Equatable {
        public let at: Date
        public let version: String
        public let build: String
        public let profile: ProvisioningProfile
        /// Names the app and its extensions go by in crash reports.
        public let executables: Set<String>
        /// Why the app was installed but not launched, when a launch was asked for.
        public let launchProblem: String?
    }

    public enum State: Codable, Sendable, Equatable {
        case running(step: Step)
        case installed(install: Install)
        case failed(step: Step, at: Date, failure: DeployFailure)

    }

    public let app: String
    /// Id of the device deployed to. Nil in runs saved when there was only one, which all went to the default.
    public let device: String?
    public let startedAt: Date
    public let source: SourceRepo.Snapshot
    public let configuration: String
    public let launches: Bool
    public let log: String
    /// Where the phone downloads the app from in a remote deploy.
    public internal(set) var link: String?
    public internal(set) var state: State

    public var steps: [Step] {
        if link != nil { return [.build, .offer] }
        return [.findPhone, .build, .install] + (launches ? [.launch] : [])
    }

    public func number(of step: Step) -> Int { steps.firstIndex(of: step)! + 1 }

    public var isRunning: Bool { if case .running = state { true } else { false } }
    public var install: Install? { if case .installed(let install) = state { install } else { nil } }
    public var failure: DeployFailure? { if case .failed(_, _, let failure) = state { failure } else { nil } }

    /// How long it took to get the app onto the phone.
    public var duration: TimeInterval? { install?.at.timeIntervalSince(startedAt) }

    public var logURL: URL { URL(fileURLWithPath: log) }
    public var iconURL: URL { directory.appending(path: "icon.png") }
    var directory: URL { logURL.deletingLastPathComponent() }
}

extension [DeployRun] {
    public func on(_ device: Config.Device, of config: Config) -> [DeployRun] {
        filter { ($0.device ?? config.defaultDevice.id) == device.id }
    }

    /// The run that put the app on the device, given the newest runs of one device first.
    public var lastInstalled: DeployRun? { first { $0.install != nil } }
}

/// What `ios-deploy run --json` prints when the deploy could not start, so there is no run.
public struct NotStarted: Codable, Sendable {
    public let failure: DeployFailure

    public init(failure: DeployFailure) { self.failure = failure }
}
