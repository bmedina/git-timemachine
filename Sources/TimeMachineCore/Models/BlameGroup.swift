import Foundation

public struct BlameGroup: Identifiable, Sendable {
    public let id: Int            // index of the group (0-based)
    public let commitHash: String
    public let author: String
    public let authorDate: Date
    public let lines: [BlameLine]

    public init(id: Int, commitHash: String, author: String, authorDate: Date, lines: [BlameLine]) {
        self.id = id
        self.commitHash = commitHash
        self.author = author
        self.authorDate = authorDate
        self.lines = lines
    }
}
