import Foundation

/// Parses `git log --follow --format=... --name-status` output into FileHistory.
///
/// Expected format uses null-byte delimited fields:
/// `\0COMMIT\0<sha>\0<author>\0<email>\0<author-time>\0<committer>\0<committer-email>\0<committer-time>\0<parents>\0<summary>`
/// followed by name-status lines like `R100\told\tnew` or `M\tpath`.
public struct LogParser: Sendable {
    public init() {}

    public func parse(_ output: String, currentFilePath: String) -> FileHistory {
        let lines = output.components(separatedBy: "\n")
        var entries: [FileHistoryEntry] = []
        var trackedPath = currentFilePath
        var currentCommit: Commit?
        var currentPath: String?

        for line in lines {
            if line.hasPrefix("\0COMMIT\0") {
                // Flush previous commit if any
                if let commit = currentCommit {
                    entries.append(FileHistoryEntry(
                        commit: commit,
                        filePath: currentPath ?? trackedPath
                    ))
                }

                currentCommit = parseCommitLine(line)
                currentPath = trackedPath
                continue
            }

            // Name-status lines (between commits)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Rename: R100\told/path\tnew/path (or R097, etc.)
            if trimmed.hasPrefix("R") {
                let parts = trimmed.split(separator: "\t", omittingEmptySubsequences: false)
                if parts.count >= 3 {
                    let oldPath = String(parts[1])
                    // This commit renamed oldPath -> newPath.
                    // Since log is newest-first, commits before this one used oldPath.
                    trackedPath = oldPath
                    currentPath = String(parts[2])
                }
            }
            // M, A, D lines don't change the tracked path
        }

        // Flush last commit
        if let commit = currentCommit {
            entries.append(FileHistoryEntry(
                commit: commit,
                filePath: currentPath ?? trackedPath
            ))
        }

        return FileHistory(entries: entries)
    }

    private func parseCommitLine(_ line: String) -> Commit? {
        // Fields: \0COMMIT\0sha\0author\0email\0author-time\0committer\0committer-email\0committer-time\0parents\0summary
        let fields = line.components(separatedBy: "\0")
        // fields[0] = "" (before first \0), fields[1] = "COMMIT", fields[2..] = data
        guard fields.count >= 11 else { return nil }

        let sha = fields[2]
        let author = fields[3]
        let authorEmail = fields[4]
        let authorTime = TimeInterval(fields[5]) ?? 0
        let committer = fields[6]
        let committerEmail = fields[7]
        let committerTime = TimeInterval(fields[8]) ?? 0
        let parents = fields[9]
        let summary = fields[10]

        return Commit(
            id: sha,
            shortHash: String(sha.prefix(8)),
            author: author,
            authorEmail: authorEmail,
            authorDate: Date(timeIntervalSince1970: authorTime),
            committer: committer,
            committerEmail: committerEmail,
            committerDate: Date(timeIntervalSince1970: committerTime),
            summary: summary,
            body: "",
            parentHashes: parents.isEmpty ? [] : parents.split(separator: " ").map(String.init)
        )
    }
}
