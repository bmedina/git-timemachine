import Foundation

public struct BlameParser: Sendable {
    public init() {}

    public func parse(_ output: String, commitHash: String, filePath: String) -> BlameResult {
        var commits: [String: CommitBuilder] = [:]
        var lines: [BlameLine] = []

        var currentSHA: String?
        var currentOrigLine: Int = 0
        var currentFinalLine: Int = 0

        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let str = String(line)

            // Line content starts with a tab
            if str.hasPrefix("\t") {
                guard let sha = currentSHA, let builder = commits[sha] else { continue }
                let content = String(str.dropFirst())
                lines.append(BlameLine(
                    id: currentFinalLine,
                    commitHash: sha,
                    originalLineNumber: currentOrigLine,
                    author: builder.author ?? "Unknown",
                    authorDate: builder.authorDate ?? Date.distantPast,
                    content: content
                ))
                currentSHA = nil
                continue
            }

            // Header line: <sha> <orig-line> <final-line> [<group-count>]
            if str.count >= 40, let firstSpace = str.firstIndex(of: " ") {
                let potentialSHA = String(str[str.startIndex..<firstSpace])
                if potentialSHA.count >= 40 && potentialSHA.allSatisfy(\.isHexDigit) {
                    currentSHA = potentialSHA
                    let parts = str.split(separator: " ")
                    if parts.count >= 3 {
                        currentOrigLine = Int(parts[1]) ?? 0
                        currentFinalLine = Int(parts[2]) ?? 0
                    }
                    if commits[potentialSHA] == nil {
                        commits[potentialSHA] = CommitBuilder(sha: potentialSHA)
                    }
                    continue
                }
            }

            // Metadata lines
            guard let sha = currentSHA, commits[sha] != nil else { continue }

            if str.hasPrefix("author ") {
                commits[sha]?.author = String(str.dropFirst(7))
            } else if str.hasPrefix("author-mail ") {
                commits[sha]?.authorEmail = String(str.dropFirst(12)).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            } else if str.hasPrefix("author-time ") {
                if let timestamp = TimeInterval(str.dropFirst(12)) {
                    commits[sha]?.authorDate = Date(timeIntervalSince1970: timestamp)
                }
            } else if str.hasPrefix("committer ") {
                commits[sha]?.committer = String(str.dropFirst(10))
            } else if str.hasPrefix("committer-mail ") {
                commits[sha]?.committerEmail = String(str.dropFirst(15)).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            } else if str.hasPrefix("committer-time ") {
                if let timestamp = TimeInterval(str.dropFirst(15)) {
                    commits[sha]?.committerDate = Date(timeIntervalSince1970: timestamp)
                }
            } else if str.hasPrefix("summary ") {
                commits[sha]?.summary = String(str.dropFirst(8))
            }
            // Skip other fields (author-tz, committer-tz, filename, previous, boundary, etc.)
        }

        let commitMap = commits.mapValues { $0.toCommit() }
        return BlameResult(commitHash: commitHash, filePath: filePath, lines: lines, commits: commitMap)
    }
}

private struct CommitBuilder {
    let sha: String
    var author: String?
    var authorEmail: String?
    var authorDate: Date?
    var committer: String?
    var committerEmail: String?
    var committerDate: Date?
    var summary: String?

    func toCommit() -> Commit {
        Commit(
            id: sha,
            shortHash: String(sha.prefix(8)),
            author: author ?? "Unknown",
            authorEmail: authorEmail ?? "",
            authorDate: authorDate ?? .distantPast,
            committer: committer ?? "Unknown",
            committerEmail: committerEmail ?? "",
            committerDate: committerDate ?? .distantPast,
            summary: summary ?? "",
            body: "",
            parentHashes: []
        )
    }
}
