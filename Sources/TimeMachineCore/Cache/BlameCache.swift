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

    public var count: Int { store.count }

    public func clear() {
        store.removeAll()
    }

    private struct Key: Hashable {
        let commitHash: String
        let filePath: String
    }
}
