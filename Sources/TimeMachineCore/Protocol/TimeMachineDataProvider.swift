public protocol TimeMachineDataProvider: Sendable {
    func repositoryRoot(for path: String) async throws -> String
    func fileContent(at filePath: String, commit: String, in repoPath: String) async throws -> String
    func blame(for filePath: String, at commitHash: String, in repoPath: String) async throws -> BlameResult
    func fileHistory(for filePath: String, in repoPath: String) async throws -> FileHistory
    func commitDetail(for commitHash: String, in repoPath: String) async throws -> Commit
    func gitVersion() async throws -> String
    /// Returns the URL string for `remote.origin.url`, or nil if no remote is configured.
    func remoteOriginURL(in repoPath: String) async -> String?
}
