import Testing
@testable import TimeMachineCore

@Suite("GitCLI Tests")
struct GitCLITests {
    @Test func repositoryRootFindsRoot() async throws {
        // This test requires running inside a git repo
        let cli = GitCLI()
        let root = try await cli.repositoryRoot(for: ".")
        #expect(!root.isEmpty)
    }
}
