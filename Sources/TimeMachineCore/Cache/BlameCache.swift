/// Thread-safe cache for BlameResults, keyed by (commitHash, filePath).
/// Caches the full file history — no eviction.
public actor BlameCache {
    private var store: [Key: BlameResult] = [:]

    public init() {}

    public func get(commitHash: String, filePath: String) -> BlameResult? {
        store[Key(commitHash: commitHash, filePath: filePath)]
    }

    public func set(_ result: BlameResult, commitHash: String, filePath: String) {
        store[Key(commitHash: commitHash, filePath: filePath)] = result
    }

    /// Returns the slider index ranges where the given group exists in cached blames.
    ///
    /// Returns one range per contiguous run of commits where the group is present,
    /// so the result may be discontinuous if the group disappears and reappears.
    ///
    /// A cached blame "contains" the group if it has a group with the same commitHash
    /// where all of the stored group's originalLineNumbers are a subset of that group's
    /// lines. This mirrors the resolveSelection logic: consecutive (no split) and
    /// handles expansion when going back in time.
    public func lifetimeRanges(for group: BlameGroup, history: FileHistory) -> [ClosedRange<Int>] {
        let targetHash = group.commitHash
        let targetLineNumbers = Set(group.lines.map(\.originalLineNumber))
        var ranges: [ClosedRange<Int>] = []
        var rangeStart: Int?
        for sliderIdx in 0...history.sliderMaxIndex {
            let entry = history.entry(atSliderIndex: sliderIdx)
            let key = Key(commitHash: entry.commit.id, filePath: entry.filePath)
            let blame = store[key]
            let hasMatch = blame.map { b in
                b.groups.contains { g in
                    guard g.commitHash == targetHash else { return false }
                    let gLineNumbers = Set(g.lines.map(\.originalLineNumber))
                    return targetLineNumbers.isSubset(of: gLineNumbers)
                }
            } ?? false
            if hasMatch {
                if rangeStart == nil { rangeStart = sliderIdx }
            } else if let start = rangeStart {
                ranges.append(start...(sliderIdx - 1))
                rangeStart = nil
            }
        }
        if let start = rangeStart {
            ranges.append(start...history.sliderMaxIndex)
        }
        return ranges
    }

    public var count: Int { store.count }

    public func clear() {
        store.removeAll()
    }

    private struct Key: Hashable {
        let commitHash: String
        let filePath: String
    }
}
