import Foundation

public actor GitCLI: TimeMachineDataProvider {
    public init() {}

    public func repositoryRoot(for path: String) async throws -> String {
        let result = try await run(
            ["git", "rev-parse", "--show-toplevel"],
            workingDirectory: path
        )
        let root = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !root.isEmpty else {
            throw GitTimeMachineError.notAGitRepository(path: path)
        }
        return root
    }

    public func fileContent(at filePath: String, commit: String, in repoPath: String) async throws -> String {
        try await run(
            ["git", "show", "\(commit):\(filePath)"],
            workingDirectory: repoPath
        )
    }

    public func blame(for filePath: String, at commitHash: String, in repoPath: String) async throws -> BlameResult {
        if await isBinaryFile(filePath, at: commitHash, in: repoPath) {
            throw GitTimeMachineError.binaryFile(path: filePath)
        }
        let output = try await run(
            ["git", "blame", "--porcelain", commitHash, "--", filePath],
            workingDirectory: repoPath
        )
        let parser = BlameParser()
        return parser.parse(output, commitHash: commitHash, filePath: filePath)
    }

    /// Returns true if the file at the given commit is binary, using `git diff --numstat`
    /// against the empty tree. Binary files are reported as `-\t-\t<path>` in numstat output.
    private func isBinaryFile(_ filePath: String, at commitHash: String, in repoPath: String) async -> Bool {
        // The empty tree SHA is a git constant representing an empty repository state.
        let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
        guard let output = try? await run(
            ["git", "diff", "--numstat", emptyTree, commitHash, "--", filePath],
            workingDirectory: repoPath
        ) else { return false }
        return output.hasPrefix("-\t-\t")
    }

    public func fileHistory(for filePath: String, in repoPath: String) async throws -> FileHistory {
        let format = "%x00COMMIT%x00%H%x00%an%x00%ae%x00%at%x00%cn%x00%ce%x00%ct%x00%P%x00%s"
        let output = try await run(
            ["git", "log", "--follow", "--format=\(format)", "--name-status", "--", filePath],
            workingDirectory: repoPath
        )
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GitTimeMachineError.fileNotInHistory(path: filePath)
        }
        let parser = LogParser()
        return parser.parse(output, currentFilePath: filePath)
    }

    public func commitDetail(for commitHash: String, in repoPath: String) async throws -> Commit {
        let format = "%H%x00%an%x00%ae%x00%at%x00%cn%x00%ce%x00%ct%x00%P%x00%s%x00%b"
        let output = try await run(
            ["git", "log", "-1", "--format=\(format)", commitHash],
            workingDirectory: repoPath
        )
        let fields = output.components(separatedBy: "\0")
        guard fields.count >= 10 else {
            throw GitTimeMachineError.parseError(context: "Failed to parse commit \(commitHash)")
        }
        let sha = fields[0]
        let parents = fields[7]
        return Commit(
            id: sha,
            shortHash: String(sha.prefix(8)),
            author: fields[1],
            authorEmail: fields[2],
            authorDate: Date(timeIntervalSince1970: TimeInterval(fields[3]) ?? 0),
            committer: fields[4],
            committerEmail: fields[5],
            committerDate: Date(timeIntervalSince1970: TimeInterval(fields[6]) ?? 0),
            summary: fields[8],
            body: fields[9].trimmingCharacters(in: .whitespacesAndNewlines),
            parentHashes: parents.isEmpty ? [] : parents.split(separator: " ").map(String.init)
        )
    }

    public func validateGitVersion() async throws {
        let output = try await run(
            ["git", "--version"],
            workingDirectory: "/"
        )
        let versionString = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = versionString.split(separator: " ")
        guard parts.count >= 3 else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionString, minimum: "2.20")
        }
        let versionToken = String(parts[2])
        let components = versionToken.split(separator: ".").compactMap { Int($0) }
        guard components.count >= 2 else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionToken, minimum: "2.20")
        }
        guard components[0] > 2 || (components[0] == 2 && components[1] >= 20) else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionToken, minimum: "2.20")
        }
    }

    public func remoteOriginURL(in repoPath: String) async -> String? {
        let output = try? await run(
            ["git", "config", "--get", "remote.origin.url"],
            workingDirectory: repoPath
        )
        let trimmed = output?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func run(_ arguments: [String], workingDirectory: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            // Drain pipes continuously to prevent the ~64KB macOS pipe buffer from filling
            // up and deadlocking the process. Without this, large outputs (e.g. git log for
            // 3K+ commits) block the process from exiting, so terminationHandler never fires
            // and the app hangs indefinitely.
            //
            // PipeBuffer wraps a Data accumulator behind a lock so it can be shared safely
            // between readabilityHandler (runs on FileHandle's internal queue) and
            // terminationHandler (runs on Process's internal queue).
            let stdoutBuf = PipeBuffer()
            let stderrBuf = PipeBuffer()
            stdout.fileHandleForReading.readabilityHandler = { stdoutBuf.append($0.availableData) }
            stderr.fileHandleForReading.readabilityHandler = { stderrBuf.append($0.availableData) }

            process.terminationHandler = { _ in
                // Stop handlers, then flush any bytes written between the last handler
                // invocation and process exit.
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                let outString = stdoutBuf.drain(from: stdout.fileHandleForReading)
                let errString = stderrBuf.drain(from: stderr.fileHandleForReading)

                if process.terminationStatus == 0 {
                    continuation.resume(returning: outString)
                } else {
                    continuation.resume(throwing: GitTimeMachineError.gitCommandFailed(
                        command: arguments.joined(separator: " "),
                        exitCode: process.terminationStatus,
                        stderr: errString
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

/// Thread-safe accumulator for pipe output.
///
/// `readabilityHandler` and `terminationHandler` run on different threads. This class
/// wraps a `Data` buffer behind a lock so both can safely append to it. Marked
/// `@unchecked Sendable` because the lock provides the required mutual exclusion that
/// the Swift compiler cannot verify statically.
private final class PipeBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.withLock { data.append(chunk) }
    }

    /// Reads any remaining bytes from `handle`, appends them, and returns the full
    /// accumulated output as a UTF-8 string. Call this exactly once after setting
    /// the corresponding `readabilityHandler` to `nil`.
    func drain(from handle: FileHandle) -> String {
        lock.withLock {
            data.append(handle.readDataToEndOfFile())
            return String(data: data, encoding: .utf8) ?? ""
        }
    }
}
