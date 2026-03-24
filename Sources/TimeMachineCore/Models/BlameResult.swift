import Foundation

public struct BlameResult: Sendable {
    public let commitHash: String
    public let filePath: String
    public let lines: [BlameLine]
    public let commits: [String: Commit]  // SHA -> Commit lookup
    public let dateRange: ClosedRange<Date>
    public let groups: [BlameGroup]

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
        self.dateRange = BlameResult.computeDateRange(lines: lines)
        self.groups = BlameResult.computeGroups(lines: lines)
    }

    /// Returns the group in this result that contains the given group's lines, or nil.
    ///
    /// A match requires the same commitHash and that all of the given group's
    /// originalLineNumbers are a subset of the candidate group's lines. This handles
    /// both the exact case and expansion going back in time (where the group is larger).
    /// If lines were inserted in the middle, the original lines are split across multiple
    /// groups and no single group passes the subset test, so nil is returned.
    public func findGroup(matching target: BlameGroup) -> BlameGroup? {
        let targetLineNumbers = Set(target.lines.map(\.originalLineNumber))
        return groups.first { g in
            guard g.commitHash == target.commitHash else { return false }
            return targetLineNumbers.isSubset(of: Set(g.lines.map(\.originalLineNumber)))
        }
    }

    private static func computeDateRange(lines: [BlameLine]) -> ClosedRange<Date> {
        var minDate: Date?
        var maxDate: Date?
        for line in lines {
            let d = line.authorDate
            if minDate == nil || d < minDate! { minDate = d }
            if maxDate == nil || d > maxDate! { maxDate = d }
        }
        guard let lo = minDate, let hi = maxDate else {
            let now = Date()
            return now...now
        }
        if lo == hi { return lo...lo.addingTimeInterval(1) }
        return lo...hi
    }

    private static func computeGroups(lines: [BlameLine]) -> [BlameGroup] {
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
}
