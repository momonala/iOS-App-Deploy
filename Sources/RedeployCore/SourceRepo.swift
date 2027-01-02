import Foundation

public struct SourceRepo: Sendable {
    /// What a deploy was built from.
    public struct Snapshot: Codable, Sendable, Equatable {
        public let checkout: String
        public let commit: String
        public let subject: String
        public let branch: String
        public let uncommittedChanges: Bool
        let commitCount: Int
    }

    public let url: URL

    public init(url: URL) { self.url = url }

    func snapshot() async throws -> Snapshot {
        Snapshot(
            checkout: url.path,
            commit: try await git("rev-parse", "--short", "HEAD"),
            subject: try await git("log", "-1", "--format=%s"),
            branch: try await git("branch", "--show-current"),
            uncommittedChanges: try await !git("status", "--porcelain").isEmpty,
            commitCount: Int(try await git("rev-list", "--count", "HEAD")) ?? 1
        )
    }

    /// Checks that `other` is a checkout of the same repo and has the `.env` this one builds with.
    func requireSameRepo(as other: SourceRepo) async throws {
        let commonDirectory = ["rev-parse", "--path-format=absolute", "--git-common-dir"]
        guard try await run(commonDirectory) == other.run(commonDirectory) else {
            throw DeployFailure(kind: .project, message: "\(other.url.path) is not a checkout of \(url.path)")
        }
        func hasEnv(_ repo: SourceRepo) -> Bool {
            FileManager.default.fileExists(atPath: repo.url.appending(path: ".env").path)
        }
        guard hasEnv(other) || !hasEnv(self) else {
            throw DeployFailure(
                kind: .project, message: "\(other.url.path) has no .env, so the app would be built without its keys",
                fix: "cp '\(url.path)/.env' '\(other.url.path)/.env'"
            )
        }
    }

    /// Compares contents rather than hashes, so a history rewrite that changes no files is not pending.
    public func pendingChanges(since commit: String) async throws -> PendingChanges? {
        guard try await git("rev-parse", "--short", "HEAD") != commit else { return nil }
        let subject = try await git("log", "-1", "--format=%s")
        guard let diff = try? await git("diff", "--name-only", commit, "HEAD", "--") else {
            return PendingChanges(size: .unknown, latestSubject: subject)
        }
        let files = diff.split(separator: "\n").count
        guard files > 0 else { return nil }
        guard (try? await git("merge-base", "--is-ancestor", commit, "HEAD")) != nil,
              let commits = Int(try await git("rev-list", "--count", "\(commit)..HEAD"))
        else { return PendingChanges(size: .rewritten(files: files), latestSubject: subject) }
        return PendingChanges(size: .commits(commits, files: files), latestSubject: subject)
    }

    private func git(_ arguments: String...) async throws -> String { try await run(arguments) }

    private func run(_ arguments: [String]) async throws -> String {
        let output = try await Shell.run("git", ["-C", url.path] + arguments)
        guard output.succeeded else {
            throw DeployFailure(kind: .project, message: "git \(arguments[0]) failed in \(url.path): \(output.stderr.trimmed)")
        }
        return output.stdout.trimmed
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
