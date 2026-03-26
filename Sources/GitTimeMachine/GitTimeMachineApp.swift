import AppKit
import SwiftUI
import TimeMachineCore
import TimeMachineUI

// MARK: - AppDelegate

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// MARK: - DocumentCoordinator

/// Coordinates window creation across the app. Captures the `openWindow` action
/// from SwiftUI and provides methods for opening files, showing the open panel,
/// and handling URL scheme events.
@Observable @MainActor
private final class DocumentCoordinator {
    var openWindowAction: OpenWindowAction?
    private var didHandleLaunch = false

    func captureOpenWindow(_ action: OpenWindowAction) {
        openWindowAction = action
    }

    func handleLaunchIfNeeded() {
        guard !didHandleLaunch else { return }
        didHandleLaunch = true

        let args = ProcessInfo.processInfo.arguments
        if args.count >= 2 {
            let raw = args[1]
            let resolved = raw.hasPrefix("/")
                ? raw
                : FileManager.default.currentDirectoryPath + "/" + raw
            openFile(at: URL(filePath: resolved))
        } else {
            openNewFileDialog()
        }
    }

    func openFile(at fileURL: URL) {
        openWindowAction?(value: fileURL)
    }

    func openNewFileDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(at: url)
    }

    func handleOpenURL(_ url: URL) {
        guard url.scheme == "git-timemachine",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let file = comps.queryItems?.first(where: { $0.name == "file" })?.value
        else { return }
        openFile(at: URL(filePath: file))
    }
}

// MARK: - TimeMachineCommands

private struct TimeMachineCommands: Commands {
    @FocusedValue(\.timeMachineViewModel) var viewModel: TimeMachineViewModel?
    @FocusedValue(\.timeMachineViewActions) var actions: TimeMachineViewActions?
    let installer: CLIInstallerState
    let coordinator: DocumentCoordinator

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) { }

        CommandGroup(after: .appInfo) {
            Divider()
            if installer.status == .installed {
                Button("Command Line Tool Installed \u{2713}") { }
                    .disabled(true)
            } else if installer.status == .installedStale {
                Button("Update Command Line Tool\u{2026}") {
                    Task { await installer.install() }
                }
                .disabled(installer.isInstalling)
            } else {
                // .notInstalled or .foreignBinary
                Button("Install Command Line Tool\u{2026}") {
                    if installer.status == .foreignBinary {
                        installer.showForeignBinaryAlert = true
                    } else {
                        Task { await installer.install() }
                    }
                }
                .disabled(installer.isInstalling)
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Open\u{2026}") {
                coordinator.openNewFileDialog()
            }
            .keyboardShortcut("o")

            Divider()

            Button("Diff Against Previous Version") {
                viewModel?.diffAgainstPreviousVersion()
            }
            .keyboardShortcut("d")
            .disabled(viewModel?.canDiffAgainstPreviousVersion != true)
        }

        CommandMenu("Find") {
            Button("Find\u{2026}") {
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

            Button("Go to Line\u{2026}") {
                actions?.openGoToLine()
            }
            .keyboardShortcut("l")
            .disabled(actions == nil)
        }
    }
}

// MARK: - WindowFramePersistence

/// Saves and restores the document window frame across launches via UserDefaults.
/// Uses NSViewRepresentable to get a reference to the underlying NSWindow.
private struct WindowFramePersistence: NSViewRepresentable {
    static let key = "documentWindowFrame"

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            context.coordinator.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        private var observations: [Any] = []

        func attach(to window: NSWindow) {
            // Restore saved frame — deferred so it runs after SwiftUI's initial layout
            if let saved = UserDefaults.standard.string(forKey: WindowFramePersistence.key) {
                let rect = NSRectFromString(saved)
                if rect != .zero {
                    DispatchQueue.main.async {
                        window.setFrame(rect, display: true, animate: false)
                    }
                }
            }

            let nc = NotificationCenter.default
            observations.append(
                nc.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                    self?.save(window)
                })
            observations.append(
                nc.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
                    self?.save(window)
                })
        }

        private func save(_ window: NSWindow) {
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: WindowFramePersistence.key)
        }

        deinit {
            observations.forEach { NotificationCenter.default.removeObserver($0) }
        }
    }
}

// MARK: - DocumentWindowContent

/// Per-window content that creates its own ViewModel and wires up installer alerts.
private struct DocumentWindowContent: View {
    @State private var viewModel: TimeMachineViewModel
    @Bindable var installer: CLIInstallerState

    init(fileURL: URL, installer: CLIInstallerState) {
        self._viewModel = State(initialValue: TimeMachineViewModel(
            provider: GitCLI(),
            fileURL: fileURL
        ))
        self.installer = installer
    }

    var body: some View {
        TimeMachineView(viewModel: viewModel)
            .background(WindowFramePersistence())
            .focusedValue(\.cliInstallerState, installer)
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
                    "\(CLIInstaller.installPath) already exists and was not installed by Git Time Machine. Replace it?"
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

// MARK: - CoordinatorView

/// Invisible view that captures `openWindow`, handles initial launch logic,
/// and receives URL scheme events.
private struct CoordinatorView: View {
    let coordinator: DocumentCoordinator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task {
                coordinator.captureOpenWindow(openWindow)
                coordinator.handleLaunchIfNeeded()
                // Hide the coordinator window — it exists only to capture openWindow
                DispatchQueue.main.async {
                    for window in NSApp.windows where window.identifier?.rawValue == "coordinator" {
                        window.orderOut(nil)
                    }
                }
            }
            .onOpenURL { coordinator.handleOpenURL($0) }
    }
}

// MARK: - GitTimeMachineApp

@main
struct GitTimeMachineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let installer = CLIInstallerState()
    private let coordinator = DocumentCoordinator()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        // Invisible coordinator window — captures openWindow, handles launch + URL events
        Window("", id: "coordinator") {
            CoordinatorView(coordinator: coordinator)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        // Document windows — one per file
        WindowGroup("Git Time Machine", for: URL.self) { $fileURL in
            if let fileURL {
                DocumentWindowContent(fileURL: fileURL, installer: installer)
            }
        }
        .commands {
            TimeMachineCommands(installer: installer, coordinator: coordinator)
        }
    }
}
