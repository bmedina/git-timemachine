import AppKit
import SwiftUI
import TimeMachineCore
import TimeMachineUI

private struct TimeMachineCommands: Commands {
    @FocusedValue(\.timeMachineViewModel) var viewModel: TimeMachineViewModel?
    @FocusedValue(\.timeMachineViewActions) var actions: TimeMachineViewActions?

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) { }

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

@main
struct GitTimeMachineApp: App {
    let viewModel: TimeMachineViewModel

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
            TimeMachineView(viewModel: viewModel)
                .onOpenURL { url in
                    guard url.scheme == "git-timemachine",
                          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                          let fileParam = components.queryItems?.first(where: { $0.name == "file" })?.value
                    else { return }
                    viewModel.switchFile(to: fileParam)
                }
        }
        .commands {
            TimeMachineCommands()
        }
    }
}
