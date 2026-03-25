import Foundation

public enum GitTimeMachineError: LocalizedError {
    case notAGitRepository(path: String)
    case fileNotFound(path: String)
    case gitCommandFailed(command: String, exitCode: Int32, stderr: String)
    case parseError(context: String)
    case fileNotInHistory(path: String)
    case gitVersionTooOld(found: String, minimum: String)
    case binaryFile(path: String)

    public var errorDescription: String? {
        switch self {
        case .notAGitRepository(let path):
            return "Not a git repository: \(path)"
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .gitCommandFailed(let command, let exitCode, let stderr):
            return "Git command failed (\(exitCode)): \(command)\n\(stderr)"
        case .parseError(let context):
            return "Parse error: \(context)"
        case .fileNotInHistory(let path):
            return "File has no git history:\n\(path)"
        case .gitVersionTooOld(let found, let minimum):
            return "Git version \(found) is too old, minimum required: \(minimum)"
        case .binaryFile(let path):
            return "Binary file cannot be annotated:\n\(path)"
        }
    }
}
