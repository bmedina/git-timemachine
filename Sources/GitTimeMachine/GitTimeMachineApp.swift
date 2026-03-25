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
        guard args.count >= 2 else {
            fputs("usage: git-timemachine <file>\n", stderr)
            exit(1)
        }
        NSApplication.shared.setActivationPolicy(.regular)
        let raw = args[1]
        let filePath = raw.hasPrefix("/") ? raw : FileManager.default.currentDirectoryPath + "/" + raw
        viewModel = MainActor.assumeIsolated {
            TimeMachineViewModel(provider: GitCLI(), filePath: filePath)
        }
    }

    var body: some Scene {
        Window("Git TimeMachine", id: "main") {
            TimeMachineView(viewModel: viewModel)
        }
        .commands {
            TimeMachineCommands()
        }
    }
}
