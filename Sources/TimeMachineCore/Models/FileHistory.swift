import Foundation

public struct FileHistoryEntry: Sendable {
    public let commit: Commit
    public let filePath: String  // path at that commit (changes on rename)

    public init(commit: Commit, filePath: String) {
        self.commit = commit
        self.filePath = filePath
    }
}

public struct FileHistory: Sendable {
    /// Ordered newest-first
    public let entries: [FileHistoryEntry]

    public init(entries: [FileHistoryEntry]) {
        self.entries = entries
    }

    /// Slider index 0 = oldest, index (count-1) = newest
    public func entry(atSliderIndex index: Int) -> FileHistoryEntry {
        let reversed = entries.count - 1 - index
        return entries[max(0, min(reversed, entries.count - 1))]
    }

    public var sliderMaxIndex: Int {
        max(0, entries.count - 1)
    }
}
