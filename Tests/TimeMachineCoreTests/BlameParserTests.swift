import Testing
import Foundation
@testable import TimeMachineCore

@Suite("BlameParser Tests")
struct BlameParserTests {
    let parser = BlameParser()

    func loadFixture(_ name: String) throws -> String {
        let testFile = #filePath
        let testDir = (testFile as NSString).deletingLastPathComponent
        let path = testDir + "/Fixtures/\(name)"
        return try String(contentsOfFile: path, encoding: .utf8)
    }

    @Test func parsesSimpleBlame() throws {
        let output = try loadFixture("blame_porcelain_simple.txt")
        let result = parser.parse(output, commitHash: "HEAD", filePath: "src/main.swift")

        #expect(result.lines.count == 3)
        #expect(result.commits.count == 2)

        // First line
        let line1 = result.lines[0]
        #expect(line1.id == 1)
        #expect(line1.content == "import Foundation")
        #expect(line1.author == "Alice Smith")
        #expect(line1.commitHash == "aabbccdd00112233445566778899aabbccddeeff")
        #expect(line1.originalLineNumber == 1)

        // Second line — same commit, metadata not repeated
        let line2 = result.lines[1]
        #expect(line2.id == 2)
        #expect(line2.content == "print(\"hello\")")
        #expect(line2.author == "Alice Smith")

        // Third line — different commit
        let line3 = result.lines[2]
        #expect(line3.id == 3)
        #expect(line3.content == "exit(0)")
        #expect(line3.author == "Bob Jones")
        #expect(line3.commitHash == "1122334455667788990011223344556677889900")
    }

    @Test func parsesCommitMetadata() throws {
        let output = try loadFixture("blame_porcelain_simple.txt")
        let result = parser.parse(output, commitHash: "HEAD", filePath: "src/main.swift")

        let aliceCommit = result.commits["aabbccdd00112233445566778899aabbccddeeff"]
        #expect(aliceCommit != nil)
        #expect(aliceCommit?.author == "Alice Smith")
        #expect(aliceCommit?.authorEmail == "alice@example.com")
        #expect(aliceCommit?.summary == "Initial commit")
        #expect(aliceCommit?.shortHash == "aabbccdd")

        let bobCommit = result.commits["1122334455667788990011223344556677889900"]
        #expect(bobCommit != nil)
        #expect(bobCommit?.author == "Bob Jones")
        #expect(bobCommit?.summary == "Add exit call")
    }

    @Test func dateRangeSpansAllLines() throws {
        let output = try loadFixture("blame_porcelain_simple.txt")
        let result = parser.parse(output, commitHash: "HEAD", filePath: "src/main.swift")

        let range = result.dateRange
        #expect(range.lowerBound == Date(timeIntervalSince1970: 1700000000))
        #expect(range.upperBound == Date(timeIntervalSince1970: 1700100000))
    }

    @Test func handlesEmptyOutput() {
        let result = parser.parse("", commitHash: "HEAD", filePath: "empty.swift")
        #expect(result.lines.isEmpty)
        #expect(result.commits.isEmpty)
    }
}
