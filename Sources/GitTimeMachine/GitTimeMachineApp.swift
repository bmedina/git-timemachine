import AppKit
import SwiftUI
import TimeMachineCore
import TimeMachineUI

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
    }
}
