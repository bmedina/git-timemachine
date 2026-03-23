import Testing
import Foundation
@testable import TimeMachineCore

@Suite("LogParser Tests")
struct LogParserTests {
    let parser = LogParser()

    // Helper: builds a commit line in the format LogParser expects
    // \0COMMIT\0<sha>\0<author>\0<email>\0<author-time>\0<committer>\0<committer-email>\0<committer-time>\0<parents>\0<summary>
    func commitLine(
        sha: String,
        author: String = "Alice Smith",
        email: String = "alice@example.com",
        authorTime: Int = 1700000000,
        committer: String = "Alice Smith",
        committerEmail: String = "alice@example.com",
        committerTime: Int = 1700000000,
        parents: String = "",
        summary: String = "A commit"
    ) -> String {
        "\0COMMIT\0\(sha)\0\(author)\0\(email)\0\(authorTime)\0\(committer)\0\(committerEmail)\0\(committerTime)\0\(parents)\0\(summary)"
    }

    let sha1 = "aabbccdd00112233445566778899aabbccddeeff"
    let sha2 = "1122334455667788990011223344556677889900"
    let sha3 = "ffeeddccbbaa99887766554433221100ffeeddcc"

    @Test func parsesSimpleHistory() {
        let output = [
            commitLine(sha: sha1, authorTime: 1700100000, summary: "Add exit call"),
            "M\tsrc/main.swift",
            "",
            commitLine(sha: sha2, authorTime: 1700000000, summary: "Initial commit"),
            "A\tsrc/main.swift",
        ].joined(separator: "\n")

        let history = parser.parse(output, currentFilePath: "src/main.swift")

        #expect(history.entries.count == 2)
        // entries are newest-first
        #expect(history.entries[0].commit.id == sha1)
        #expect(history.entries[0].commit.summary == "Add exit call")
        #expect(history.entries[0].filePath == "src/main.swift")
        #expect(history.entries[1].commit.id == sha2)
        #expect(history.entries[1].commit.summary == "Initial commit")
        #expect(history.entries[1].filePath == "src/main.swift")
    }

    @Test func sliderIndexMapsCorrectly() {
        let output = [
            commitLine(sha: sha1, authorTime: 1700200000, summary: "Third"),
            "M\tsrc/main.swift",
            "",
            commitLine(sha: sha2, authorTime: 1700100000, summary: "Second"),
            "M\tsrc/main.swift",
            "",
            commitLine(sha: sha3, authorTime: 1700000000, summary: "First"),
            "A\tsrc/main.swift",
        ].joined(separator: "\n")

        let history = parser.parse(output, currentFilePath: "src/main.swift")
        #expect(history.entries.count == 3)
        #expect(history.sliderMaxIndex == 2)

        // Index 0 = oldest
        #expect(history.entry(atSliderIndex: 0).commit.summary == "First")
        // Index 2 = newest
        #expect(history.entry(atSliderIndex: 2).commit.summary == "Third")
        // Index 1 = middle
        #expect(history.entry(atSliderIndex: 1).commit.summary == "Second")
    }

    @Test func tracksRenames() {
        let output = [
            commitLine(sha: sha1, authorTime: 1700200000, summary: "Edit after rename"),
            "M\tnew/path.swift",
            "",
            commitLine(sha: sha2, authorTime: 1700100000, summary: "Rename file"),
            "R100\told/path.swift\tnew/path.swift",
            "",
            commitLine(sha: sha3, authorTime: 1700000000, summary: "Initial"),
            "A\told/path.swift",
        ].joined(separator: "\n")

        let history = parser.parse(output, currentFilePath: "new/path.swift")
        #expect(history.entries.count == 3)

        // Newest: file is at new/path.swift
        #expect(history.entries[0].filePath == "new/path.swift")
        // Rename commit: file was renamed from old to new, so at this commit it's new/path.swift
        #expect(history.entries[1].filePath == "new/path.swift")
        // Before rename: file was at old/path.swift
        #expect(history.entries[2].filePath == "old/path.swift")
    }

    @Test func parsesCommitMetadata() {
        let output = [
            commitLine(
                sha: sha1,
                author: "Bob Jones",
                email: "bob@example.com",
                authorTime: 1700100000,
                committer: "Alice Smith",
                committerEmail: "alice@example.com",
                committerTime: 1700100500,
                parents: "abc123 def456",
                summary: "Merge feature"
            ),
            "M\tfile.swift",
        ].joined(separator: "\n")

        let history = parser.parse(output, currentFilePath: "file.swift")
        #expect(history.entries.count == 1)

        let commit = history.entries[0].commit
        #expect(commit.author == "Bob Jones")
        #expect(commit.authorEmail == "bob@example.com")
        #expect(commit.committer == "Alice Smith")
        #expect(commit.committerEmail == "alice@example.com")
        #expect(commit.shortHash == String(sha1.prefix(8)))
        #expect(commit.parentHashes == ["abc123", "def456"])
        #expect(commit.summary == "Merge feature")
    }

    @Test func handlesEmptyOutput() {
        let history = parser.parse("", currentFilePath: "file.swift")
        #expect(history.entries.isEmpty)
    }

    @Test func handlesMultipleRenames() {
        let output = [
            commitLine(sha: sha1, authorTime: 1700300000, summary: "Latest"),
            "M\tc.swift",
            "",
            commitLine(sha: sha2, authorTime: 1700200000, summary: "Rename b to c"),
            "R100\tb.swift\tc.swift",
            "",
            commitLine(sha: sha3, authorTime: 1700100000, summary: "Rename a to b"),
            "R100\ta.swift\tb.swift",
            "",
            commitLine(sha: "0000000000000000000000000000000000000000", authorTime: 1700000000, summary: "Create a"),
            "A\ta.swift",
        ].joined(separator: "\n")

        let history = parser.parse(output, currentFilePath: "c.swift")
        #expect(history.entries.count == 4)

        #expect(history.entries[0].filePath == "c.swift")
        #expect(history.entries[1].filePath == "c.swift")
        #expect(history.entries[2].filePath == "b.swift")
        #expect(history.entries[3].filePath == "a.swift")
    }
}
