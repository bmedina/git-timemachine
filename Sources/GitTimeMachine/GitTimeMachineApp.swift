import AppKit
import ArgumentParser
import SwiftUI
import TimeMachineCore
import TimeMachineUI

@main
struct GitTimeMachineCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "git-timemachine",
        abstract: "A timelapse view for git file history"
    )

    @Argument(help: "Path to the file to view")
    var filePath: String

    mutating func run() throws {
        // Resolve to absolute path
        let absPath: String
        if filePath.hasPrefix("/") {
            absPath = filePath
        } else {
            absPath = FileManager.default.currentDirectoryPath + "/" + filePath
        }

        // Verify file exists
        guard FileManager.default.fileExists(atPath: absPath) else {
            throw GitTimeMachineError.fileNotFound(path: absPath)
        }

        // Find repo root synchronously before launching UI
        let dirPath = (absPath as NSString).deletingLastPathComponent
        let gitCLI = GitCLI()
        var repoRoot: String = ""
        var gitError: Error?

        let semaphore = DispatchSemaphore(value: 0)
        Task {
            do {
                repoRoot = try await gitCLI.repositoryRoot(for: dirPath)
            } catch {
                gitError = error
            }
            semaphore.signal()
        }
        semaphore.wait()

        if let error = gitError {
            throw error
        }

        // Launch the GUI
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        let fileName = (absPath as NSString).lastPathComponent
        window.title = "Git TimeMachine — \(fileName)"
        window.center()

        let provider = GitCLI()
        let view = TimeMachineView(provider: provider, filePath: absPath, repoRoot: repoRoot)
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)

        let delegate = AppDelegate()
        app.delegate = delegate
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
