/// How the source at HEAD differs from what is installed.
public struct PendingChanges: Equatable, Sendable {
    public enum Size: Equatable, Sendable {
        case commits(Int, files: Int)
        /// History was rewritten, so the installed commit is not an ancestor of HEAD.
        case rewritten(files: Int)
        /// Git no longer has the installed commit.
        case unknown
    }

    public let size: Size
    public let latestSubject: String

    public init(size: Size, latestSubject: String) {
        self.size = size
        self.latestSubject = latestSubject
    }

    public var summary: String {
        switch size {
        case .commits(let count, _): "\(count) new commit\(count == 1 ? "" : "s")"
        case .rewritten(let files): "\(Self.filesText(files)) changed"
        case .unknown: "Changed"
        }
    }

    public var detail: String {
        switch size {
        case .commits(_, let files): "\(summary) · \(Self.filesText(files))"
        case .rewritten, .unknown: summary
        }
    }

    private static func filesText(_ count: Int) -> String { "\(count) file\(count == 1 ? "" : "s")" }
}
