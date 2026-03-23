import Foundation

public struct Commit: Identifiable, Hashable, Sendable {
    public let id: String           // full SHA
    public let shortHash: String    // first 8 chars
    public let author: String
    public let authorEmail: String
    public let authorDate: Date
    public let committer: String
    public let committerEmail: String
    public let committerDate: Date
    public let summary: String      // first line of message
    public let body: String         // rest of message
    public let parentHashes: [String]

    public init(
        id: String,
        shortHash: String,
        author: String,
        authorEmail: String,
        authorDate: Date,
        committer: String,
        committerEmail: String,
        committerDate: Date,
        summary: String,
        body: String,
        parentHashes: [String]
    ) {
        self.id = id
        self.shortHash = shortHash
        self.author = author
        self.authorEmail = authorEmail
        self.authorDate = authorDate
        self.committer = committer
        self.committerEmail = committerEmail
        self.committerDate = committerDate
        self.summary = summary
        self.body = body
        self.parentHashes = parentHashes
    }
}
