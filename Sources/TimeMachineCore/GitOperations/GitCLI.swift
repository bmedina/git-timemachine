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
        let output = try await run(
            ["git", "blame", "--porcelain", commitHash, "--", filePath],
            workingDirectory: repoPath
        )
        let parser = BlameParser()
        return parser.parse(output, commitHash: commitHash, filePath: filePath)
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

    public func gitVersion() async throws -> String {
        let output = try await run(
            ["git", "--version"],
            workingDirectory: "/"
        )
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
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

            process.terminationHandler = { _ in
                let outData = stdout.fileHandleForReading.readDataToEndOfFile()
                let errData = stderr.fileHandleForReading.readDataToEndOfFile()
                let outString = String(data: outData, encoding: .utf8) ?? ""
                let errString = String(data: errData, encoding: .utf8) ?? ""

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
                continuation.resume(throwing: error)
            }
        }
    }
}
