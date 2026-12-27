import Foundation
import RedeployCore

struct SourceRepo {
    let url: URL

    /// Compares contents rather than hashes, so a history rewrite that changes no files is not pending.
    func pendingChanges(since commit: String) async -> PendingChanges? {
        let (headStatus, head) = await git("log", "-1", "--format=%h%n%s")
        let lines = head.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard headStatus == 0, lines.count == 2, lines[0] != commit else { return nil }
        let subject = String(lines[1])

        let (diffStatus, diff) = await git("diff", "--name-only", commit, "HEAD", "--")
        guard diffStatus == 0 else { return PendingChanges(size: .unknown, latestSubject: subject) }
        let files = diff.split(separator: "\n").count
        guard files > 0 else { return nil }

        let (ancestorStatus, _) = await git("merge-base", "--is-ancestor", commit, "HEAD")
        let (countStatus, count) = await git("rev-list", "--count", "\(commit)..HEAD")
        guard ancestorStatus == 0, countStatus == 0, let commits = Int(count) else {
            return PendingChanges(size: .rewritten(files: files), latestSubject: subject)
        }
        return PendingChanges(size: .commits(commits, files: files), latestSubject: subject)
    }

    private func git(_ arguments: String...) async -> (Int32, String) {
        await ProcessRunner.output(URL(fileURLWithPath: "/usr/bin/git"), ["-C", url.path] + arguments)
    }
}
