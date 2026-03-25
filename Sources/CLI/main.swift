import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("usage: git-timemachine <file>\n", stderr)
    exit(1)
}

let rawPath = CommandLine.arguments[1]
let filePath = URL(fileURLWithPath: rawPath, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL

guard FileManager.default.fileExists(atPath: filePath.path) else {
    fputs("git-timemachine: \(filePath.path): no such file\n", stderr)
    exit(1)
}

let cliURL = URL(fileURLWithPath: CommandLine.arguments[0], relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
let macosDir = cliURL.deletingLastPathComponent()

// Detect bundle layout: .../GitTimeMachine.app/Contents/MacOS/git-timemachine
let contentsDir = macosDir.deletingLastPathComponent()
let appURL = contentsDir.deletingLastPathComponent()
let isInBundle = contentsDir.lastPathComponent == "Contents" && appURL.pathExtension == "app"

let process = Process()

if isInBundle {
    // Production: launch the .app bundle via `open` so macOS handles activation.
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [appURL.path, "--args", filePath.path]
} else {
    // Dev mode (swift run): exec the GUI binary directly from the same build dir.
    let guiBinary = macosDir.appendingPathComponent("GitTimeMachineApp")
    guard FileManager.default.fileExists(atPath: guiBinary.path) else {
        fputs("git-timemachine: GUI binary not found at \(guiBinary.path)\n", stderr)
        fputs("git-timemachine: run `swift build` first\n", stderr)
        exit(1)
    }
    process.executableURL = guiBinary
    process.arguments = [filePath.path]
}

do {
    try process.run()
    process.waitUntilExit()
    exit(process.terminationStatus)
} catch {
    fputs("git-timemachine: failed to launch app: \(error)\n", stderr)
    exit(1)
}
