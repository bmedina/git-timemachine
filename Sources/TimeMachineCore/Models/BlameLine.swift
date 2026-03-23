import Foundation

public struct BlameLine: Identifiable, Sendable {
    public let id: Int                 // 1-based line number in current view
    public let commitHash: String      // SHA of commit that last touched this line
    public let originalLineNumber: Int // line number in the originating commit
    public let author: String
    public let authorDate: Date
    public let content: String         // line text (no leading tab)

    public init(
        id: Int,
        commitHash: String,
        originalLineNumber: Int,
        author: String,
        authorDate: Date,
        content: String
    ) {
        self.id = id
        self.commitHash = commitHash
        self.originalLineNumber = originalLineNumber
        self.author = author
        self.authorDate = authorDate
        self.content = content
    }
}
