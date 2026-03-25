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

        // Find repo root and check git version synchronously before launching UI
        let dirPath = (absPath as NSString).deletingLastPathComponent
        let gitCLI = GitCLI()
        var repoRoot: String = ""
        var gitError: Error?

        let semaphore = DispatchSemaphore(value: 0)
        Task {
            do {
                // Check git version (require 2.20+)
                let versionStr = try await gitCLI.gitVersion()
                try Self.checkGitVersion(versionStr)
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
        // run() is synchronous and called before NSApp.run(), so we are on the
        // main thread — MainActor.assumeIsolated lets us construct @MainActor
        // objects here and wire them together.
        MainActor.assumeIsolated {
            let viewModel = TimeMachineViewModel(provider: provider, filePath: absPath, repoRoot: repoRoot)
            let view = TimeMachineView(viewModel: viewModel)
            window.contentView = NSHostingView(rootView: view)
            window.makeKeyAndOrderFront(nil)

            let delegate = AppDelegate()
            delegate.viewModel = viewModel
            app.delegate = delegate
        }
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}

extension GitTimeMachineCommand {
    /// Parses "git version X.Y.Z" and checks >= 2.20
    static func checkGitVersion(_ versionOutput: String) throws {
        // e.g. "git version 2.39.3 (Apple Git-146)"
        let parts = versionOutput.split(separator: " ")
        guard parts.count >= 3 else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionOutput, minimum: "2.20")
        }
        let versionStr = String(parts[2])
        let components = versionStr.split(separator: ".").compactMap { Int($0) }
        guard components.count >= 2 else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionStr, minimum: "2.20")
        }
        let major = components[0]
        let minor = components[1]
        guard major > 2 || (major == 2 && minor >= 20) else {
            throw GitTimeMachineError.gitVersionTooOld(found: versionStr, minimum: "2.20")
        }
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var viewModel: TimeMachineViewModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Git TimeMachine", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let diffItem = NSMenuItem(title: "Diff Against Previous Version", action: #selector(diffAgainstPreviousVersion), keyEquivalent: "d")
        fileMenu.addItem(diffItem)
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    @objc func diffAgainstPreviousVersion() {
        viewModel?.diffAgainstPreviousVersion()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(diffAgainstPreviousVersion) {
            return viewModel?.canDiffAgainstPreviousVersion ?? false
        }
        return true
    }
}
