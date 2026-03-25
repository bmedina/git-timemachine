# Plan: CLI/GUI Split — Architectural Evolution

Separate the single `git-timemachine` executable into two binaries embedded in a
proper `.app` bundle:

1. **`git-timemachine`** (CLI) — validates args, resolves paths, launches the GUI app
2. **`GitTimeMachine`** (GUI) — proper SwiftUI `App` with `.commands {}` menus

Both executables live inside `GitTimeMachine.app/Contents/MacOS/`. The CLI finds
the GUI via relative path from its own location in the bundle. A symlink from
`/usr/local/bin/git-timemachine` into the bundle puts the CLI on the user's PATH.

Multi-document support is deferred to a separate effort.

---

## Phase 1: SwiftUI App Lifecycle

Single executable, no bundling yet. Three commits.

### Commit 1A — Move git validation into async ViewModel flow ✓

Currently `GitTimeMachineApp.swift` blocks the main thread with `DispatchSemaphore`
to check git version and resolve repo root *before* creating the window. SwiftUI
`App` doesn't allow blocking before the scene appears, so this must move into async
code first.

Changes:

- `TimeMachineViewModel.init` drops the `repoRoot` parameter. Accepts `provider` +
  `filePath` only. `repoRoot` and `relativePath` become `private(set) var`, set by
  `validateAndLoad()`.
- New `validateAndLoad()` async method on the ViewModel:
  1. Validates file exists
  2. Calls `provider.validateGitVersion()` (throws if git < 2.20)
  3. Resolves repo root via `provider.repositoryRoot(for:)`
  4. Calls existing `loadHistory()`
  5. Errors shown in UI via `loadingMessage`/`error` (not stderr + exit)
- Git version parsing and minimum-version enforcement moved into `GitCLI.validateGitVersion()`
  in `TimeMachineCore` (not the ViewModel). Protocol method is `validateGitVersion() async throws`
  with no return value.
- `TimeMachineView.task` calls `validateAndLoad()` instead of `loadHistory()`.
- The entry point (`GitTimeMachineApp.swift`) still uses `ParsableCommand` for now —
  it just stops doing the synchronous git validation and passes only the file path.
- Update `architecture.md`.

### Commit 1B — Replace ParsableCommand with SwiftUI App

- Rewrite `GitTimeMachineApp.swift`:
  - `@main struct GitTimeMachineApp: App` with `Window` scene
  - Parse `ProcessInfo.processInfo.arguments` manually
  - If no file arg: print usage to stderr, `exit(1)`
- Remove `AppDelegate` class entirely.
- Remove `swift-argument-parser` from `Package.swift`.
- Menus temporarily gone (restored in next commit).
- Update `architecture.md`.

### Commit 1C — Restore menus via SwiftUI `.commands {}`

- Add `.commands {}` modifier to the `Window` scene.
- Use `@FocusedValue` to publish the ViewModel from `TimeMachineView`.
- Rebuild menu items:
  - File > Diff Against Previous Version (⌘D), with validation
  - File > Close Window (⌘W)
  - Standard Edit menu (copy, select all — needed for text selection in detail views)
  - Find menu items (⌘F, ⌘G, ⇧⌘G) if not handled automatically by SwiftUI
- Update `architecture.md`.

---

## Phase 2: App Bundle + Embedded CLI

### Commit 2A — Create app bundle build script + icon

- Copy the Time Machine icon from
  `/System/Applications/Time Machine.app/Contents/Resources/AppIcon.icns` into
  `Resources/AppIcon.icns` (checked into repo).
- Create `Resources/Info.plist`:
  ```xml
  CFBundleIdentifier:    com.git-timemachine
  CFBundleName:          Git TimeMachine
  CFBundleExecutable:    GitTimeMachine
  CFBundleIconFile:      AppIcon
  LSMinimumSystemVersion: 15.0
  ```
- Rename the SPM executable target from `git-timemachine` to `GitTimeMachineApp` in
  `Package.swift` (the product becomes the GUI binary).
- Create `Makefile` with targets:
  - `make build` — `swift build -c release`
  - `make bundle` — assembles `build/GitTimeMachine.app/`:
    ```
    GitTimeMachine.app/
      Contents/
        MacOS/
          GitTimeMachine     (GUI executable)
        Resources/
          AppIcon.icns
        Info.plist
    ```
  - `make install` — copies `.app` to `/Applications/`
- Remove the explicit `NSApplication.shared.setActivationPolicy(.regular)` call
  from `GitTimeMachineApp.init` — the bundle's `Info.plist` now handles this.
- Update `architecture.md`.

### Commit 2B — Add CLI target embedded in the bundle

- New SPM executable target: `git-timemachine`, depends only on `Foundation`.
- ~30 lines of code:
  1. Parse `CommandLine.arguments[1]` as file path
  2. Resolve to absolute path
  3. Validate file exists (fast fail with clear message)
  4. Find the GUI app: CLI lives at
     `GitTimeMachine.app/Contents/MacOS/git-timemachine`, so the app bundle is
     `../../..` relative to the CLI's own executable path
  5. Launch: `open <resolved-app-path> --args <absolute-file-path>`
  6. Exit
- Update `Makefile`: `make bundle` copies *both* executables into `Contents/MacOS/`:
  ```
  GitTimeMachine.app/
    Contents/
      MacOS/
        GitTimeMachine       (GUI)
        git-timemachine      (CLI)
      Resources/
        AppIcon.icns
      Info.plist
  ```
- Update `architecture.md`.

### Commit 2C — URL scheme + file switching

Register a custom URL scheme so the app can receive file-open requests while
already running. This is the foundation for the CLI install (2D) and later
multi-document support (switching from `Window` to `WindowGroup` will
naturally open new windows per URL instead of reusing the existing one).

#### URL scheme

Scheme: `git-timemachine://open?file=/absolute/path/to/file`

- Add `CFBundleURLTypes` to `Resources/Info.plist`:
  ```xml
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>git-timemachine</string>
      </array>
      <key>CFBundleURLName</key>
      <string>com.git-timemachine.open</string>
    </dict>
  </array>
  ```

#### ViewModel: `switchFile(to:)`

New method on `TimeMachineViewModel`:

1. Cancels any in-flight blame/preload tasks.
2. Resets all state (history, blame, selection, caches, errors).
3. Sets the new `filePath`.
4. Calls `validateAndLoad()` — which re-resolves repo root, loads history, etc.

This is a clean "start over with a different file" operation.

#### `.onOpenURL` handler

Add `.onOpenURL` to the `Window` scene in `GitTimeMachineApp`:

```swift
Window("Git TimeMachine", id: "main") {
    TimeMachineView(viewModel: viewModel)
}
.commands { TimeMachineCommands() }
.onOpenURL { url in
    guard url.scheme == "git-timemachine",
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let fileParam = components.queryItems?.first(where: { $0.name == "file" })?.value
    else { return }
    viewModel.switchFile(to: fileParam)
}
```

When the app is already running, macOS delivers the URL to the running instance.
When the app is not running, macOS launches it and delivers the URL after launch.

#### Handling launch-via-URL (no CLI args)

Currently the app exits if `args.count < 2`. With URL scheme support, the app
may be launched by macOS with no file argument (just the URL). Adjust `init`:

- If a file argument is present (args[1]), use it as before (direct launch).
- If no file argument, don't exit — show a blank/loading state and wait for
  `.onOpenURL` to deliver the file path. This also handles the case where the
  user double-clicks the `.app` without a file.

#### Changes

- `Resources/Info.plist`: add `CFBundleURLTypes`.
- `TimeMachineViewModel`: add `switchFile(to:)`.
- `GitTimeMachineApp.swift`: add `.onOpenURL` handler, adjust init for
  no-argument launch.
- Update `architecture.md`.

### Commit 2D — GUI-driven CLI install

Install a small **shell script** to `/usr/local/bin/git-timemachine` that
launches the app via its URL scheme. The script resolves the file path and
opens `git-timemachine://open?file=...`, so macOS Launch Services finds the
app wherever it lives — moving the app never breaks the CLI. If the app is
already running, the URL is delivered to the existing instance, which switches
to the requested file via `switchFile(to:)` (from 2C).

#### The installed script

```bash
#!/bin/bash
# Installed by Git TimeMachine.app — do not edit
set -euo pipefail
if [ $# -eq 0 ]; then
  echo "usage: git-timemachine <file>" >&2; exit 1
fi
filepath="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
[ -f "$filepath" ] || { echo "error: $filepath does not exist" >&2; exit 1; }
encoded=$(python3 -c "import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1]))" "$filepath")
open "git-timemachine://open?file=$encoded"
```

The `# Installed by Git TimeMachine.app` marker lets the app identify its own
script vs. an unrelated tool with the same name. The file path is URL-encoded
to handle spaces and special characters.

#### Install mechanism

New utility: `CLIInstaller` (in `TimeMachineUI`, or a new lightweight target).
Provides:

- `status() -> CLIInstallStatus` — returns `.notInstalled`, `.installed`,
  `.installedStale` (script exists with our marker but wrong content),
  or `.foreignBinary` (file exists without our marker).
- `install() async throws` — writes the script to `/usr/local/bin/git-timemachine`
  and `chmod +x`. Uses AppleScript `do shell script ... with administrator privileges`
  to get authorization, since `/usr/local/bin` is root-owned.

#### Menu item

Add **Git TimeMachine > Install Command Line Tool…** to the app menu (in
`TimeMachineCommands`). The menu item label reflects current status:

| Status | Label | Action |
|--------|-------|--------|
| `.notInstalled` | Install Command Line Tool… | Install |
| `.installed` | Command Line Tool Installed ✓ | Disabled |
| `.installedStale` | Update Command Line Tool… | Reinstall |
| `.foreignBinary` | Install Command Line Tool… | Alert: existing file not ours, offer to overwrite or cancel |

#### First-launch prompt

On startup, after `validateAndLoad()` succeeds, if `CLIInstaller.status()` is
`.notInstalled`:

- Check `UserDefaults` for `cliInstallPromptDismissed`. If not set, show an
  alert: *"Install command line tool? This lets you run `git-timemachine <file>`
  from Terminal."* with **Install** / **Not Now** buttons.
- **Not Now** sets `cliInstallPromptDismissed = true` so the prompt doesn't
  recur. The menu item remains available for manual install later.

#### On-launch repair check

Each launch (regardless of first-launch flag), if status is `.installedStale`
(our marker present but content differs — e.g. after an app update changes the
script), show a non-intrusive banner or alert offering to update.

#### Changes

- New `CLIInstaller` utility with `status()` and `install()` methods.
- New menu item in `TimeMachineCommands`.
- First-launch prompt logic in `GitTimeMachineApp` (after window appears).
- `Makefile`: `make install` copies the `.app` to `/Applications/` (no symlink).
  The CLI install is the app's responsibility now.
- The embedded CLI binary from 2B remains in the bundle — it's still useful
  for `swift run git-timemachine <file>` during development and as a fallback
  for advanced users who prefer a direct symlink.
- Update `architecture.md`.

---

## What stays unchanged

- **`TimeMachineCore`** — no changes except ViewModel init signature in 1A.
- **`TimeMachineUI`** — minimal changes (`@FocusedValue` in 1C, `validateAndLoad()`
  in 1A).
- **Tests** — no changes needed.
- **`Window` scene** (not `WindowGroup`) — multi-doc deferred.

## Development workflow after Phase 2

- **GUI directly:** `swift run GitTimeMachineApp <file>` — runs the GUI without a
  bundle (no icon, but fully functional). Primary dev workflow.
- **Full bundle:** `make bundle` then open the `.app` — tests the real install
  path end-to-end.
- **Embedded CLI:** `swift run git-timemachine <file>` — runs the CLI, which needs
  the bundle to exist (run `make bundle` first). Only needed for integration testing.
- **Installed CLI:** after using the in-app "Install Command Line Tool" feature
  (or `make install` + manual install from the app), `/usr/local/bin/git-timemachine`
  uses `open -b` and works regardless of where the `.app` lives.

## Risk notes

- **`Window` vs `WindowGroup`:** `Window` creates exactly one window instance.
  With the URL scheme (2C), a second CLI invocation switches the existing window
  to the new file rather than opening a second window. Multi-doc will switch to
  `WindowGroup`, where each URL open naturally creates a new window — the
  `.onOpenURL` handler and `switchFile` method remain the same.
- **Local dev flow:** `swift run GitTimeMachineApp <file>` is the primary dev
  workflow. The CLI-launches-app path requires `make bundle` but is only needed for
  integration testing.
- **URL scheme without bundle:** When running via `swift run` (no bundle), the
  `git-timemachine://` URL scheme won't be registered with Launch Services.
  Direct CLI args still work. The URL scheme only matters for the installed
  `.app` + CLI script flow.
- **`/usr/local/bin` permissions:** The installed script requires admin authorization.
  AppleScript `do shell script ... with administrator privileges` provides a
  standard macOS authentication prompt. If the user is not an admin, the install
  will fail gracefully with a message.
- **Launch Services registration:** The URL scheme is registered when macOS first
  indexes the app (on first launch or when moved to `/Applications/`). If the user
  somehow runs the CLI script before the app has ever been opened, `open` will fail
  with "no application knows how to open this URL." Unlikely since the install
  happens from within the running app.
- **Name collision:** If `/usr/local/bin/git-timemachine` already exists from
  another tool, the installer checks for our marker comment before overwriting.
  Without the marker, it prompts the user rather than silently clobbering.
- **URL encoding:** File paths with spaces, Unicode, or special characters are
  URL-encoded by the CLI script (via `python3 urllib.parse.quote`) and decoded
  by `URLComponents` on the app side. This should handle all valid macOS paths.
