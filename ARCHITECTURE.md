# Git TimeMachine — Architecture

A macOS GUI tool that replicates Perforce's timelapse view for git. Shows a file's
blame-annotated content at any point in its history, with a slider to travel through time.

## Package Structure

Three SPM targets; one executable in the app bundle:

```
GitTimeMachineApp (executable → GitTimeMachine in the bundle)
  └── TimeMachineUI (SwiftUI views + ViewModel)
        └── TimeMachineCore (models, git operations, protocol)
```

**Platform:** macOS 15+

```
Sources/
  GitTimeMachine/
    GitTimeMachineApp.swift         App entry point, multi-document coordinator, window lifecycle
Resources/
  dark_icon.svg                     App icon source (dark variant, used as the single icon)
  light_icon.svg                    App icon source (light variant, kept for reference)
  AppIcon.icns                      Generated app icon (run `make icns` to rebuild)
  Info.plist                        Bundle metadata (identifier, name, icon, min OS)
scripts/
  make_icns.sh                      Converts dark_icon.svg → AppIcon.icns via rsvg-convert + iconutil
Makefile                            icns / build / bundle / install targets
  TimeMachineCore/
    Models/
      Commit.swift                  Full commit metadata
      BlameLine.swift               Single blamed line
      BlameGroup.swift              Contiguous lines from same commit
      BlameResult.swift             Full blame + commit lookup table
      FileHistory.swift             Ordered commit history for a file
    GitOperations/
      GitCLI.swift                  Actor wrapping git subprocess execution
      BlameParser.swift             Parses git blame --porcelain
      LogParser.swift               Parses git log --follow with rename tracking
    Protocol/
      TimeMachineDataProvider.swift Async protocol for all git queries
    Cache/
      BlameCache.swift              Actor-based (commitHash, filePath) → BlameResult cache
    GitHubURL.swift                 Utility: converts git remote URLs → github.com web URLs
    GitTimeMachineError.swift       Typed errors for all failure modes
  TimeMachineUI/
    TimeMachineView.swift           Top-level layout, keyboard handling
    TimeMachineViewModel.swift      @Observable state, debouncing, selection logic
    CommitSlider.swift              Horizontal slider with index counter
    BlameTextView.swift             LazyVStack of blamed lines, scroll controller
    GutterView.swift                Line number, date, author columns
    CommitDetailView.swift          Collapsible commit panel (current + selected), resizable when expanded
    ColorMapping.swift              Date → green gradient background color
    FontConfig.swift                Configurable monospace font
    FindBarView.swift               Floating overlay bar (go-to-line, text search)
    FocusedValues.swift             FocusedValues extension + TimeMachineViewActions + CLIInstallerState key
    CLIInstaller.swift              CLIInstallStatus, CLIInstaller (static helpers), CLIInstallerState (@Observable)
Tests/
  TimeMachineCoreTests/
    BlameParserTests.swift          Fixture-based porcelain parser tests
    LogParserTests.swift            History + rename tracking tests
    GitCLITests.swift               Integration test against real git
  Fixtures/
    blame_porcelain_simple.txt      Captured git blame output
```

## Protocol Boundary

All git interaction goes through `TimeMachineDataProvider`:

```swift
public protocol TimeMachineDataProvider: Sendable {
    func repositoryRoot(for path: String) async throws -> String
    func fileHistory(for filePath: String, in repoPath: String) async throws -> FileHistory
    func blame(for filePath: String, at commitHash: String, in repoPath: String) async throws -> BlameResult
    func commitDetail(for commitHash: String, in repoPath: String) async throws -> Commit
    func fileContent(at filePath: String, commit: String, in repoPath: String) async throws -> String
    func validateGitVersion() async throws
    func remoteOriginURL(in repoPath: String) async -> String?
}
```

`GitCLI` is the sole production implementation (an `actor` wrapping `Process`).
The protocol enables future alternatives (libgit2, test mocks).

## Data Models

### Commit

Full commit metadata. `Identifiable` by SHA, `Hashable`, `Sendable`.

### BlameLine

A single line with its blame attribution: `commitHash`, `originalLineNumber`,
`author`, `authorDate`, `content`. The `id` is the 1-based display line number.

### BlameGroup

Contiguous lines attributed to the same commit. Produced by `BlameResult.groups`
(computed property). Used for visual grouping (separators, selection highlight).

### BlameResult

The complete blame for a file at one commit: `lines`, `commits` (SHA → Commit lookup),
`dateRange` (for color normalization), and `groups` (contiguous runs by commit).
`dateRange` and `groups` are stored properties computed once at init — not recomputed
on each SwiftUI render frame.

### FileHistory

Ordered list of `FileHistoryEntry` (commit + file path at that commit).
Stored newest-first. `entry(atSliderIndex:)` maps slider position (0 = oldest)
to the correct entry. `filePath` changes across entries when renames are tracked.

## Git CLI Interaction

### GitCLI Actor

Spawns `Process` for each git command. Uses `withCheckedThrowingContinuation`
to bridge the callback-based `terminationHandler` into async/await.
Captures stdout/stderr via `Pipe`.

### BlameParser

Parses `git blame --porcelain` output. Commit metadata appears only the first
time a SHA is seen; the parser accumulates metadata into a dictionary keyed by SHA.
Tab-prefixed lines (`\t<content>`) terminate each entry.

### LogParser

Parses `git log --follow --format="<null-delimited>" --name-status`.
Uses `\0COMMIT\0` sentinel to split entries. Tracks renames by watching
for `R`-status lines and updating the tracked filename for older commits.

## Concurrency Model

| Component | Isolation | Purpose |
|-----------|-----------|---------|
| `GitCLI` | `actor` | Thread-safe subprocess management |
| `BlameCache` | `actor` | Thread-safe cache reads/writes |
| `TimeMachineViewModel` | `@MainActor` | All UI state updates on main thread |
| Blame/history loading | `Task` | Background work, cancellable |
| Preloading | `Task` | Background cache warming |

Task cancellation is used throughout: moving the slider cancels any in-flight
blame load before starting a new one. Debouncing (150ms) prevents spawning
a git process for every intermediate slider position.

## Caching and Prefetching

`BlameCache` is keyed by `(commitHash, filePath)`. After initial history load,
the ViewModel starts a background preload task that iterates all commits
(newest to oldest) and caches both their blame results and full commit details
(including message body). Progress is shown in a subtle progress bar below the slider.

Commit detail cache is a `[String: Commit]` dictionary in the ViewModel, keyed by SHA.
`loadDetailCommit()` populates both `currentDetailCommit` (always loaded for the slider
position) and `selectedDetailCommit` (loaded only when a blame group is selected).
On a cache miss it immediately shows the summary-only commit from `blame.commits`
(already in memory) so the UI updates without waiting, then upgrades to the full commit
(with body) once the git subprocess completes. The old single `detailCommit` property
has been replaced by these two independent properties, with corresponding computed
helpers `currentDetailHash` and `selectedDetailHash` (replacing the old `detailCommitHash`).

Cache hits return instantly; the slider and group navigation feel snappy for
previously visited commits.

## View Hierarchy

```
TimeMachineView (VStack, owns keyboard focus)
  ├── CommitSlider
  │     Slider with integer steps, oldest-left / newest-right
  │     Index counter (no commit summary/date text under slider)
  ├── PreloadProgressView (shown during background cache fill)
  ├── Divider
  ├── CommitDetailView (current commit, collapsed by default)
  │     Collapsed: summary headline + hash/author/date in caption font
  │     Expanded: adds full commit body; panel is resizable via DetailDivider
  ├── DetailDivider (when expanded) or Divider (when collapsed)
  ├── BlameTextView (main content, fills remaining space)
  │     ScrollView [horizontal + vertical]
  │       LazyVStack of BlameLineRow
  │         GutterView (line number + GutterAnnotation) | code content
  │           .dateAndAuthor — 1st line of each blame group: date + author
  │           .commitHash    — 2nd line of multi-line groups: short hash (clickable link on GitHub remotes)
  │           .none          — remaining lines: blank gutter
  │         Background color from ColorMapping (green gradient by age)
  │         Tap to select, highlight selected line
  │         Context menu: Copy Commit SHA / Move Slider to This Commit / View Commit on GitHub (GitHub remotes only)
  ├── DetailDivider + CommitDetailView (selected commit, only when selection exists)
  │     Same collapsed/expanded behavior as current commit panel
  └── "Selection not present" indicator (when anchor not found at current commit)
```

## ViewModel (TimeMachineViewModel)

`@Observable @MainActor` class. Central state manager.

### State

- `history` / `currentIndex` — file history and slider position
- `blame` / `staleBlame` — current blame result and faded placeholder during loads
- `currentCommit` / `currentDetailCommit` — slider commit and its full-body detail commit (always loaded for the current slider position)
- `selectedDetailCommit` — full-body detail commit for the selected blame group (nil when no selection)
- `githubRepoURL` — GitHub repository base URL (nil if remote is not github.com); used to make commit hashes clickable links
- Selection: `selectionAnchor`, `selectedDisplayLine`, `selectedGroupId`,
  `selectionMissing`, `shouldScrollToSelection`
- Selection lifetime: `selectionLifetime` (slider index range), `selectedGroupLines`
  (captured commitHash + originalLineNumbers for the selected group)
- Loading: `isLoading`, `isBlameLoading`, `error`
- Preload: `preloadTotal`, `preloadCompleted`, `isPreloading`

### Key Methods

- `validateAndLoad()` — called once at startup via `.task`; validates file, checks git version, resolves repo root, then calls `loadHistory()`
- `loadHistory()` — loads history and initial blame, starts preload
- `sliderChanged(to:)` — debounced blame load on slider move
- `stepSlider(by:)` — keyboard left/right arrow navigation
- `selectLine(_:)` — tap handler, sets anchor, toggles on re-tap
- `jumpToCommit(_:)` — moves slider to commit matching given full SHA (used by context menu)
- `stepGroup(by:)` — keyboard up/down arrow group navigation
- `clearSelection()` — escape key handler
- `resolveSelection(in:)` — maps anchor to display line after blame load

### Selection Persistence

Selection is anchored by identity `(commitHash, originalLineNumber)`, not display
line number. When the slider moves and new blame loads, `resolveSelection` scans
for a matching line. If found, scrolls to it. If not found (line doesn't exist
at that commit), shows a "selection not present" indicator and clears the anchor.

### Selection Lifetime on Slider

When a blame group is selected, the slider shows a colored band indicating the lifetime
of those specific lines across history. The lifetime is the range of slider indices where
any of the group's lines (identified by `commitHash` + `originalLineNumber`) still exist.

- **Gated on preloading:** Lifetime is only computed after all blames are cached. If the
  user selects a group while preloading, the group identity is stored and the bar appears
  once preloading finishes.
- **Computation:** `BlameCache.lifetimeRange(ofLinesFrom:originalLineNumbers:history:)` scans
  all cached blames in a single actor call, checking each for matching lines.
- **Visual:** A semi-transparent accent-colored band behind the slider track, positioned via
  `GeometryReader` to align with the slider's value range.

## Scroll Architecture

Scrolling is handled entirely in the view layer via `BlameScrollController` and
a `ScrollPosition` binding on the `ScrollView` (macOS 15+).

`BlameTextView` uses `scrollPosition($scrollPos)` for all programmatic scrolling.
`onScrollGeometryChange` keeps `BlameScrollController.scrollOffset` current as the
user scrolls.

### Keyboard-driven scrolling

`BlameScrollController` emits `Command` values (`.top`, `.bottom`, `.scrollTo(row:anchor:)`).
The view converts commands to `ScrollPosition(y: offset)` using fixed `rowHeight` arithmetic,
then assigns to `$scrollPos`. The controller also tracks `currentAnchorRow` and `visibleRows`
so page-up/down can compute the right target row.

### Selection-driven scrolling — stable viewport position

When switching commits with an active selection, the selected group must appear at
*exactly* the same viewport-relative position after the switch as before.

The mechanism has two steps:

**1. Capture** — called synchronously by `TimeMachineView` (slider `onChange`) and
`KeyboardNavigation` (arrow keys) just before triggering any commit switch:

```swift
scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
```

`BlameScrollController.captureSelectionViewportY` computes and stores:

```
capturedViewportY = (anchorLine - 1) × rowHeight − scrollOffset
```

This is the pixel distance from the top of the viewport to the top of the anchor line
at the moment the user triggers the switch. `scrollOffset` is always current because
`onScrollGeometryChange` updates it on every scroll event.

**2. Restore** — called by `BlameTextView.onChange(of: scrollToLine)` after the new
blame loads and `resolveSelection` has found the matching anchor line:

```
targetOffset = (newAnchorLine - 1) × rowHeight − capturedViewportY
```

`capturedViewportY` is consumed (set to nil) after each restore so stale captures
don't affect later commit switches without a selection.

For the superset case (going back in time: the matched group is larger than the
original selection), `resolveSelection` anchors to the specific line in the new group
whose `originalLineNumber` matches the first line of the old group, so the pixel
reference point stays consistent.

## Keyboard Navigation

All key handlers live on `TimeMachineView` via `.onKeyPress`:

| Key | Action |
|-----|--------|
| Left/Right arrow | Step slider by 1 commit |
| Up/Down arrow | Move group selection to adjacent group |
| Escape | Clear selection (or dismiss find bar when open) |
| Home/End | Scroll to top/bottom of file |
| Cmd+L | Open go-to-line bar |
| Cmd+F | Open search bar |

Focus is managed with `@FocusState` + `.focusable()` + `.focusEffectDisabled()`,
requested after initial history load.

## Find Bar

`FindBarView` is a floating overlay anchored `topTrailing` of the blame content area,
animated with `.move(edge: .top).combined(with: .opacity)`. `FindBarMode` selects the active mode:

- **Go to line** (`Cmd+L`): accepts a line number, scrolls via `BlameScrollController.scrollToLine(_:)`,
  then pulses the target line yellow for ~700ms. Dismiss with Enter, Go, or Escape.

- **Search** (`Cmd+F`): case-insensitive substring search across all `blame.lines`. Shows "N of M"
  match count (or "No results" in red). Chevron up/down buttons navigate prev/next match.
  Scrolls to the current match via `BlameScrollController`. Dismiss with Escape.

`TimeMachineView` holds `@State private var findBarMode: FindBarMode` and sets it before
animating the bar open. `Cmd+F`/`Cmd+L` always update the mode, even if the bar is already visible.

`pulseLineId: Int?` flows from `TimeMachineView` → `BlameTextView` → `BlameLineRow`.
When non-nil and matching the row's line ID, a yellow overlay (`Color.yellow.opacity(0.45)`)
is rendered in the background ZStack. The parent clears it with `withAnimation(.easeOut)` after the delay.

### Search state in ViewModel

```swift
public struct SearchMatch {
    public let lineId: Int                 // 1-based line ID
    public let range: Range<String.Index>  // in BlameLine.content
}

// On TimeMachineViewModel:
public var searchQuery: String
public var searchMatches: [SearchMatch]
public var currentSearchMatchIndex: Int   // 0-based; -1 if none
public var searchScrollTrigger: Int       // incremented on each scroll-worthy change
```

Search is debounced ~100ms. `runSearch()` re-scans all lines on query change and whenever `blame`
changes (slider move). `searchScrollTrigger` is observed by `TimeMachineView` via `.onChange` to
call `scrollController.scrollToLine(_:)` for the current match.

`TimeMachineView` passes `searchMatches` and `currentSearchMatchIndex` to `BlameTextView`.
`BlameTextView` builds a `[Int: [Range<String.Index>]]` dict keyed by `lineId` and passes each
row's highlight ranges plus the current match range to `BlameLineRow`.

`BlameLineRow` builds an `AttributedString` from the line content when highlights are present,
applying `swiftUI.backgroundColor`: yellow (`Color.yellow.opacity(0.3)`) for all matches,
orange (`Color.orange.opacity(0.5)`) for the current match. Zero overhead when no search is active.

## Color Mapping

Green gradient with black text (always readable):

- Old lines: pale green `rgb(0.85, 0.95, 0.85)`
- Recent lines: medium green `rgb(0.55, 0.80, 0.55)`

Linear interpolation on `authorDate` within the blame's date range.
Recalculated each time the slider moves.

## Error Handling

```swift
public enum GitTimeMachineError: LocalizedError {
    case notAGitRepository(path: String)
    case fileNotFound(path: String)
    case gitCommandFailed(command: String, exitCode: Int32, stderr: String)
    case parseError(context: String)
    case fileNotInHistory(path: String)
    case gitVersionTooOld(found: String, minimum: String)
    case binaryFile(path: String)
}
```

- **Validation errors** (file not found, not a repo, git too old): shown as red text via `validateAndLoad()`
- **In-UI errors** (blame load failure, binary file): shown as red text in content area
- **Prefetch errors**: silently discarded
- **Detail commit errors**: falls back to summary-only commit from blame/history
- **Large commit bodies**: truncated to 2000 chars in `CommitDetailView` — `Text().textSelection(.enabled)` on macOS backs the view with a full `NSTextView` and forces synchronous layout of the entire string, causing multi-second freezes for 60KB+ merge commit messages

## Entry Point

`GitTimeMachineApp` is a SwiftUI `App` struct with two scenes: a hidden
coordinator `Window` and a `WindowGroup(for: String.self)` for document
windows. Each file opens in its own window with an independent
`TimeMachineViewModel`, `BlameCache`, and preload state — no state is shared
between windows.

### Multi-Document Architecture

**`DocumentCoordinator`** (`@Observable @MainActor`) captures the `openWindow`
environment action from the coordinator window and provides three entry points
for creating new document windows:
- `handleLaunchIfNeeded()` — parses CLI args; opens a file window or shows `NSOpenPanel`
- `openNewFileDialog()` — shows `NSOpenPanel`, then opens a window for the chosen file
- `handleOpenURL(_:)` — extracts the `file` query parameter and opens a window

**`DocumentWindowContent`** (private View in the executable target) wraps
`TimeMachineView` for each window. It creates its own `@State TimeMachineViewModel`
from the window's file path string, attaches installer alert modifiers and
the `cliInstallerState` focused value, and applies `WindowFramePersistence` as
a background view to save/restore the window frame.

**`WindowFramePersistence`** (`NSViewRepresentable`) saves and restores document
window frame across launches using `UserDefaults` key `"documentWindowFrame"`.
On attach it defers `window.setFrame(_:display:)` by one runloop pass so that
SwiftUI's initial layout does not override the restored frame. It then observes
`NSWindow.didResizeNotification` and `NSWindow.didMoveNotification` to persist
the updated frame. All document windows share the same saved frame ("last used"
geometry).

**`AppDelegate`** (`@NSApplicationDelegateAdaptor`) returns `false` from
`applicationShouldTerminateAfterLastWindowClosed` so the app stays alive with
just the menu bar when all windows are closed.

**Coordinator Window:** A hidden `Window("", id: "coordinator")` with
`.windowStyle(.hiddenTitleBar)` and `.windowResizability(.contentSize)`.
Its `.task` captures `openWindow` into the `DocumentCoordinator` and triggers
initial launch logic. Its `.onOpenURL` receives URL scheme events and opens
new windows. The window is ordered out after capturing `openWindow`.

`NSApplication.shared.setActivationPolicy(.regular)` is called in `App.init()`
because without a proper `.app` bundle (e.g. when running via
`swift run GitTimeMachineApp`), macOS defaults to a non-GUI activation policy
and no window appears. When running from the bundle, the call is redundant
but harmless.

The bundle layout is:

```
GitTimeMachine.app/
  Contents/
    MacOS/
      GitTimeMachine       (GUI executable)
    Resources/
      AppIcon.icns
    Info.plist
```

### URL Scheme

The bundle registers the `git-timemachine` URL scheme via `CFBundleURLTypes` in
`Info.plist`. The scheme is used by the installed CLI script to open files in
new windows:

```
git-timemachine://open?file=/absolute/path/to/file
```

The `.onOpenURL` handler on the coordinator window extracts the `file` query
parameter and calls `DocumentCoordinator.openFile(at:)`, which calls
`openWindow(value: path)`. When the app is
already running, macOS delivers the URL to the existing instance; when not
running, macOS launches it and delivers the URL after the coordinator window
appears.

### Menus

`TimeMachineCommands` (a private `Commands` struct in the executable target) reads
focused values via `@FocusedValue` and holds a reference to the `DocumentCoordinator`:

- `\.timeMachineViewModel` — the active `TimeMachineViewModel`, used to enable/invoke
  **File > Diff Against Previous Version (⌘D)**.
- `\.timeMachineViewActions` — a `TimeMachineViewActions` struct of closures published
  by `TimeMachineView` while focused; used to trigger the **Find menu** items
  (Find… ⌘F, Find Next ⌘G, Find Previous ⇧⌘G).
- `coordinator` — used to invoke **File > Open… (⌘O)**, which shows `NSOpenPanel`
  and opens the result in a new document window.

`TimeMachineView` publishes both focused values from its body via
`.focusedValue(\.timeMachineViewModel, viewModel)` and
`.focusedValue(\.timeMachineViewActions, ...)`. The `TimeMachineViewActions` closures
capture view-local state (`showFindBar`, `findBarMode`) and ViewModel methods so that
menu commands can open the find bar without the commands struct knowing about view
internals.

The `FocusedValues` extension and `TimeMachineViewActions` struct live in
`Sources/TimeMachineUI/FocusedValues.swift`, exported from the `TimeMachineUI` module.
`TimeMachineCommands` lives in the executable target (`GitTimeMachineApp.swift`) and
imports `TimeMachineUI` to access both. It also reads `\.cliInstallerState` to drive
the **Git TimeMachine > Install Command Line Tool…** menu item.

⌘W (Close Window) is provided automatically by SwiftUI's `WindowGroup` scene.

### CLI Install

The command-line tool is a shell script installed to `/usr/local/bin/git-timemachine`
by the in-app **Git TimeMachine > Install Command Line Tool…** menu item. The script
opens `git-timemachine://open?file=<encoded-path>` via the URL scheme, so macOS Launch
Services finds the app wherever it lives. Each invocation opens a new document window.

`CLIInstaller` (static helpers) and `CLIInstallerState` (`@Observable` class) live in
`TimeMachineUI/CLIInstaller.swift`. `CLIInstallerState` is held by `GitTimeMachineApp`,
published via `FocusedValues.cliInstallerState`, and read by `TimeMachineCommands`.

**Install status** is one of:
- `.notInstalled` — file absent
- `.installed` — our script, content matches exactly
- `.installedStale` — our marker present but content differs (app was updated)
- `.foreignBinary` — file present but our marker is absent

**Install mechanism:** `CLIInstaller.install()` writes the script to a temp file, then
runs `install -m 755 <tmp> /usr/local/bin/git-timemachine` via AppleScript
`do shell script ... with administrator privileges` on a background thread.

**Alerts (in `DocumentWindowContent`):**
- `.foreignBinary` menu click → confirmation alert before overwriting
- Install failure → error alert

**Menu item label** (in the app menu via `CommandGroup(after: .appInfo)`):
- `.notInstalled` / `.foreignBinary` → "Install Command Line Tool…"
- `.installed` → "Command Line Tool Installed ✓" (disabled)
- `.installedStale` → "Update Command Line Tool…"

All validation (file exists, git version ≥ 2.20, repo root) happens asynchronously
inside `TimeMachineViewModel.validateAndLoad()`, triggered by `TimeMachineView.task`.
Errors are shown in the UI rather than printed to stderr.

Git version parsing and minimum-version enforcement live in `GitCLI.gitVersion()`;
it throws `GitTimeMachineError.gitVersionTooOld` if git < 2.20 is found.

`TimeMachineViewModel.init` accepts only `provider` and `filePath`; `repoRoot` and
`relativePath` are populated by `validateAndLoad()` before `loadHistory()` is called.

## Testing Strategy

- **Fixture-based unit tests**: `BlameParser` and `LogParser` tested against
  captured git output files. Tests are decoupled from having a real repo.
- **Integration test**: `GitCLITests` runs against the actual repo to catch
  format drift with newer git versions.
- **Rename scenarios**: `LogParserTests` covers single and chained renames.
