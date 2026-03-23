import Foundation

public struct BlameResult: Sendable {
    public let commitHash: String
    public let filePath: String
    public let lines: [BlameLine]
    public let commits: [String: Commit]  // SHA -> Commit lookup

    public var dateRange: ClosedRange<Date> {
        guard let minDate = lines.map(\.authorDate).min(),
              let maxDate = lines.map(\.authorDate).max() else {
            let now = Date()
            return now...now
        }
        if minDate == maxDate {
            return minDate...minDate.addingTimeInterval(1)
        }
        return minDate...maxDate
    }

    public var groups: [BlameGroup] {
        var result: [BlameGroup] = []
        var currentLines: [BlameLine] = []
        var currentHash: String?

        for line in lines {
            if line.commitHash == currentHash {
                currentLines.append(line)
            } else {
                if let hash = currentHash, let first = currentLines.first {
                    result.append(BlameGroup(
                        id: result.count,
                        commitHash: hash,
                        author: first.author,
                        authorDate: first.authorDate,
                        lines: currentLines
                    ))
                }
                currentHash = line.commitHash
                currentLines = [line]
            }
        }
        if let hash = currentHash, let first = currentLines.first {
            result.append(BlameGroup(
                id: result.count,
                commitHash: hash,
                author: first.author,
                authorDate: first.authorDate,
                lines: currentLines
            ))
        }
        return result
    }

    public init(
        commitHash: String,
        filePath: String,
        lines: [BlameLine],
        commits: [String: Commit]
    ) {
        self.commitHash = commitHash
        self.filePath = filePath
        self.lines = lines
        self.commits = commits
    }
}
