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

    /// Returns the slider index range where any of the specified lines exist in cached blames.
    /// `targetHash` is the commitHash shared by all lines in the group.
    /// `originalLineNumbers` is the set of originalLineNumber values from the group.
    public func lifetimeRange(
        ofLinesFrom targetHash: String,
        originalLineNumbers: Set<Int>,
        history: FileHistory
    ) -> ClosedRange<Int>? {
        var minIdx: Int?
        var maxIdx: Int?
        for sliderIdx in 0...history.sliderMaxIndex {
            let entry = history.entry(atSliderIndex: sliderIdx)
            let key = Key(commitHash: entry.commit.id, filePath: entry.filePath)
            guard let blame = store[key] else { continue }
            let hasMatch = blame.lines.contains { line in
                line.commitHash == targetHash &&
                originalLineNumbers.contains(line.originalLineNumber)
            }
            if hasMatch {
                if minIdx == nil { minIdx = sliderIdx }
                maxIdx = sliderIdx
            }
        }
        guard let lo = minIdx, let hi = maxIdx else { return nil }
        return lo...hi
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
