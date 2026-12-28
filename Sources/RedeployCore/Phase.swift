import Foundation

public struct DeployFailure: Codable, Sendable, Equatable {
    public let message: String
    public let at: Date

    public init(message: String, at: Date) {
        self.message = message
        self.at = at
    }
}

public enum Phase: Equatable, Sendable {
    case idle
    case deploying(step: Int, total: Int, title: String, startedAt: Date)
    case failed(message: String, at: Date)

    /// A deploy in progress is live; anything else is redrawn from the saved failure, unless a later
    /// install, such as one from the terminal, has made up for it.
    public func merging(persisted failure: DeployFailure?, installedAt: Date?) -> Phase {
        if case .deploying = self { return self }
        guard let failure, failure.at >= installedAt ?? .distantPast else { return .idle }
        return .failed(message: failure.message, at: failure.at)
    }
}
