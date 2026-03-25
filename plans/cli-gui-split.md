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

### Commit 2C — Symlink install for CLI

- `make install` additionally creates a symlink:
  ```
  /usr/local/bin/git-timemachine →
      /Applications/GitTimeMachine.app/Contents/MacOS/git-timemachine
  ```
- The CLI always finds the app via relative path within the bundle. Users get
  `git-timemachine` on their PATH via the symlink.
- Update `PLAN.md` to mark architectural evolution as done.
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
  bundle (no icon, but fully functional).
- **Full bundle:** `make bundle` then use the CLI or open the `.app` — tests the
  real install path end-to-end.
- **CLI alone:** `swift run git-timemachine <file>` — runs the CLI, which needs the
  bundle to exist (run `make bundle` first).

## Risk notes

- **`Window` vs `WindowGroup`:** `Window` creates exactly one window instance. If
  the user runs the CLI twice, macOS will activate the existing app but won't open a
  second window. Acceptable for now; multi-doc will switch to `WindowGroup`.
- **Local dev flow:** `swift run GitTimeMachineApp <file>` is the primary dev
  workflow. The CLI-launches-app path requires `make bundle` but is only needed for
  integration testing.
