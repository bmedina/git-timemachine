import AppKit
import SwiftUI
import TimeMachineCore
import TimeMachineUI

// MARK: - TimeMachineCommands

private struct TimeMachineCommands: Commands {
    @FocusedValue(\.timeMachineViewModel) var viewModel: TimeMachineViewModel?
    @FocusedValue(\.timeMachineViewActions) var actions: TimeMachineViewActions?
    @FocusedValue(\.cliInstallerState) var installer: CLIInstallerState?

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) { }

        CommandGroup(after: .appInfo) {
            Divider()
            if let installer {
                if installer.status == .installed {
                    Button("Command Line Tool Installed ✓") { }
                        .disabled(true)
                } else if installer.status == .installedStale {
                    Button("Update Command Line Tool…") {
                        Task { await installer.install() }
                    }
                    .disabled(installer.isInstalling)
                } else {
                    // .notInstalled or .foreignBinary
                    Button("Install Command Line Tool…") {
                        if installer.status == .foreignBinary {
                            installer.showForeignBinaryAlert = true
                        } else {
                            Task { await installer.install() }
                        }
                    }
                    .disabled(installer.isInstalling)
                }
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Diff Against Previous Version") {
                viewModel?.diffAgainstPreviousVersion()
            }
            .keyboardShortcut("d")
            .disabled(viewModel?.canDiffAgainstPreviousVersion != true)
        }

        CommandMenu("Find") {
            Button("Find…") {
                actions?.openSearch()
            }
            .keyboardShortcut("f")
            .disabled(actions == nil)

            Button("Find Next") {
                actions?.findNext()
            }
            .keyboardShortcut("g")
            .disabled(actions == nil)

            Button("Find Previous") {
                actions?.findPrevious()
            }
            .keyboardShortcut("g", modifiers: [.shift, .command])
            .disabled(actions == nil)

            Divider()

            Button("Go to Line…") {
                actions?.openGoToLine()
            }
            .keyboardShortcut("l")
            .disabled(actions == nil)
        }
    }
}

// MARK: - MainWindowContent

/// Window content that wires up URL handling, install prompts, and focused values
/// without requiring changes to `TimeMachineView`.
private struct MainWindowContent: View {
    let viewModel: TimeMachineViewModel
    @Bindable var installer: CLIInstallerState

    var body: some View {
        TimeMachineView(viewModel: viewModel)
            .focusedValue(\.cliInstallerState, installer)
            .onOpenURL { url in
                guard url.scheme == "git-timemachine",
                      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      let fileParam = components.queryItems?.first(where: { $0.name == "file" })?.value
                else { return }
                viewModel.switchFile(to: fileParam)
            }
            // Successful install confirmation
            .alert("Command Line Tool Installed", isPresented: $installer.showInstallSuccess) {
                Button("OK", role: .cancel) { installer.showInstallSuccess = false }
            } message: {
                Text("Installed to \(CLIInstaller.installPath)\n\nUsage: git-timemachine <file>")
            }
            // Foreign binary overwrite confirmation
            .alert("Replace Existing File?", isPresented: $installer.showForeignBinaryAlert) {
                Button("Replace", role: .destructive) {
                    Task { await installer.install() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(
                    "\(CLIInstaller.installPath) already exists and was not installed by Git TimeMachine. Replace it?"
                )
            }
            // Install error
            .alert(
                "Install Failed",
                isPresented: Binding(
                    get: { installer.installError != nil },
                    set: { if !$0 { installer.installError = nil } }
                )
            ) {
                Button("OK", role: .cancel) { installer.installError = nil }
            } message: {
                Text(installer.installError ?? "")
            }
    }
}

// MARK: - GitTimeMachineApp

@main
struct GitTimeMachineApp: App {
    let viewModel: TimeMachineViewModel
    let installer = CLIInstallerState()

    init() {
        let args = ProcessInfo.processInfo.arguments
        NSApplication.shared.setActivationPolicy(.regular)
        let filePath: String
        if args.count >= 2 {
            let raw = args[1]
            filePath = raw.hasPrefix("/") ? raw : FileManager.default.currentDirectoryPath + "/" + raw
        } else {
            // Launched via URL scheme or directly from Finder with no file argument.
            // Stay open and wait for .onOpenURL to deliver the file path.
            filePath = ""
        }
        viewModel = MainActor.assumeIsolated {
            TimeMachineViewModel(provider: GitCLI(), filePath: filePath)
        }
    }

    var body: some Scene {
        Window("Git TimeMachine", id: "main") {
            MainWindowContent(viewModel: viewModel, installer: installer)
        }
        .commands {
            TimeMachineCommands()
        }
    }
}
