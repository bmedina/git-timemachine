# Git TimeMachine — Implementation Plan

A macOS GUI tool that replicates Perforce's timelapse view for git. Shows a file's
blame-annotated content at any point in its history, with a slider to travel through time.

## Features

- **Blame view**: file content with git-blame annotations, color-coded by age
  (green gradient — lighter for older, darker for recent, black text always readable)
- **Commit slider**: one notch per commit that touched the file, oldest on left
- **Left gutter**: line number, date, author for each line
- **Bottom panel**: full commit details for the selected commit
- **Selection persistence**: clicking a blame line anchors that selection by identity
  (commit + original line number), and the view tracks it as the slider moves through time
- **Rename tracking**: follows file renames across history via `git log --follow`

## Technical Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Language | Swift + SwiftUI | Primary target is macOS; SwiftUI for rapid UI |
| Platform | macOS 15+ | Latest SwiftUI features, no legacy compat needed |
| Build system | Swift Package Manager | Cross-platform, no Xcode project files needed |
| Git interaction | Shell out to `git` CLI | Handles `--follow` natively, zero dependencies, stable porcelain formats |
| App packaging | CLI executable opens window | No `.app` bundle needed for now |
| Architecture | Protocol boundary between data and UI | `TimeMachineCore` is platform-independent; UI could be swapped |
| Concurrency | async/await + actors | Modern Swift concurrency for cache and git operations |

## Architecture

### Package Structure

```
git-timemachine/
  Package.swift
  Sources/
    TimeMachineCore/           # Platform-independent library
      Models/
        Commit.swift
        BlameLine.swift
        BlameResult.swift
        FileHistory.swift
      GitOperations/
        GitCLI.swift           # Actor wrapping git process execution
        BlameParser.swift      # Parses git blame --porcelain
        LogParser.swift        # Parses git log --follow output
      Protocol/
        TimeMachineDataProvider.swift
      Cache/
        BlameCache.swift
    TimeMachineUI/             # macOS-only SwiftUI views
      TimeMachineView.swift    # Top-level layout
      TimeMachineViewModel.swift
      CommitSlider.swift
      BlameTextView.swift
      GutterView.swift
      CommitDetailView.swift
      ColorMapping.swift
    GitTimeMachine/            # CLI entry point
      GitTimeMachineApp.swift
  Tests/
    TimeMachineCoreTests/
      BlameParserTests.swift
      LogParserTests.swift
```

### Three Targets

- **`TimeMachineCore`** — models, git operations, protocol. No platform restriction.
  Pure Swift, cross-platform capable.
- **`TimeMachineUI`** — SwiftUI views and ViewModel. Depends on `TimeMachineCore`.
  Implicitly macOS-only via SwiftUI import.
- **`GitTimeMachine`** — executable. Depends on both + swift-argument-parser.

### Protocol Boundary

```swift
public protocol TimeMachineDataProvider: Sendable {
    func repositoryRoot(for path: String) async throws -> String
    func fileHistory(for filePath: String, in repoPath: String) async throws -> FileHistory
    func blame(for filePath: String, at commitHash: String, in repoPath: String) async throws -> BlameResult
    func commitDetail(for commitHash: String, in repoPath: String) async throws -> Commit
    func fileContent(at filePath: String, commit: String, in repoPath: String) async throws -> String
}
```

Any UI (SwiftUI today, Qt/GTK in the future) programs against this protocol.

## Core Data Models

### Commit

```swift
public struct Commit: Identifiable, Hashable, Sendable {
    public let id: String           // full SHA
    public let shortHash: String    // first 8 chars
    public let author: String
    public let authorEmail: String
    public let authorDate: Date
    public let committer: String
    public let committerEmail: String
    public let committerDate: Date
    public let summary: String      // first line of message
    public let body: String         // rest of message
    public let parentHashes: [String]
}
```

### BlameLine

```swift
public struct BlameLine: Identifiable, Sendable {
    public let id: Int                 // 1-based line number in current view
    public let commitHash: String      // SHA of commit that last touched this line
    public let originalLineNumber: Int // line number in the originating commit
    public let author: String
    public let authorDate: Date
    public let content: String         // line text (no leading tab)
}
```

### BlameResult

```swift
public struct BlameResult: Sendable {
    public let commitHash: String
    public let filePath: String
    public let lines: [BlameLine]
    public let commits: [String: Commit]  // SHA -> Commit lookup

    public var dateRange: ClosedRange<Date>  // computed from lines, used for color normalization
}
```

### FileHistory

```swift
public struct FileHistoryEntry: Sendable {
    public let commit: Commit
    public let filePath: String  // path at that commit (changes on rename)
}

public struct FileHistory: Sendable {
    public let entries: [FileHistoryEntry]  // ordered newest-first

    public func entry(atSliderIndex index: Int) -> FileHistoryEntry
    // index 0 = oldest, index (count-1) = newest
}
```

## Git CLI Interaction

### Robustness Strategy

1. **Use only machine-stable formats.** `git blame --porcelain` is explicitly stable for
   tooling. `git log --format` with null-byte delimiters (`%x00`) avoids ambiguity from
   special characters in author names or messages.

2. **Check git version at startup.** Require git 2.20+ for reliable `--porcelain` and
   `--follow` behavior. Run `git --version`, parse it, fail with a clear message if too old.

3. **Defensive parsing.** Parsers skip lines they don't recognize rather than crashing.
   If a blame entry is malformed, log a warning and produce a placeholder line. Future git
   versions adding new porcelain fields won't break us.

4. **Fixture-based unit tests.** Capture real `git blame --porcelain` and `git log` output
   into test fixture files. Parser tests are decoupled from having a real repo. Fixtures
   serve as documentation of the expected format.

5. **Integration test.** Creates a temporary git repo, makes commits with renames, and runs
   the full pipeline end-to-end. Catches format drift when tests run against newer git.

6. **All git interaction isolated behind `GitCLI`.** If we ever swap in libgit2, only one
   file changes.

### GitCLI Actor

An actor conforming to `TimeMachineDataProvider`. The `run()` method spawns `Process`,
captures stdout/stderr via `Pipe`, uses `withCheckedThrowingContinuation` to avoid blocking
the actor.

### BlameParser

Parses `git blame --porcelain` output. Format:

```
<sha> <orig-line> <final-line> [<num-lines-in-group>]
author <name>
author-mail <email>
author-time <unix-timestamp>
...
filename <path>
\t<line-content>
```

Commit metadata only appears the first time a SHA is seen. Parser accumulates metadata into
a dictionary keyed by SHA.

### LogParser

Parses `git log --follow --format="<null-delimited>" --name-status` output. Tracks renames
by watching for `R` status lines and updating the tracked filename for older commits.

## Caching and Async Strategy

### BlameCache

An actor keyed by `(commitHash, filePath)` with LRU eviction at ~50 entries. `GitCLI.blame()`
checks cache before spawning a process.

### Prefetching

When the slider moves to index N, the ViewModel fires background `Task`s for blame at N-1
and N+1. Errors are silently ignored (`try?`).

## UI Design

### Color Mapping

Green gradient with black text (always readable):
- **Old lines**: very light/pale green, e.g. `rgb(0.85, 0.95, 0.85)`
- **Recent lines**: medium green, e.g. `rgb(0.55, 0.80, 0.55)`

Linear interpolation on `authorDate` within the blame's date range. The range is
per-blame-result (recalculated each time the slider moves). Never darker than medium green
so black text always has good contrast. Exact values to be tuned visually.

### Selection Persistence

Selection is anchored by **identity**, not line number:

1. When the user clicks a line, store a **selection anchor**: `(commitHash, originalLineNumber)`
   from the `BlameLine`. This uniquely identifies "this line was introduced by commit X at
   original line Y."

2. When the slider moves and new blame loads, scan the new `BlameResult` for a line with the
   same `(commitHash, originalLineNumber)`.
   - If found (e.g., now at display line 542 instead of 42 because lines were added above),
     `scrollTo` it with `.center` anchor to keep it in the same viewport position.
   - If not found (slider moved to before the commit that introduced the line), the
     selection is cleared.

3. This is robust because: 500 lines added above the selection? We find it by identity and
   scroll. Line doesn't exist yet? Selection clears. Line was modified in an older
   version (different commit hash)? Anchor won't match — correct behavior, it's a different
   version.

### View Hierarchy

```
TimeMachineView (VStack)
  +-- CommitSlider (top bar, ~60px)
  |     Slider with integer steps, oldest-left / newest-right
  |     Commit summary text below slider
  +-- Divider
  +-- BlameTextView (main content, fills remaining space)
  |     ScrollView [horizontal + vertical]
  |       LazyVStack of BlameLineRow
  |         GutterView (line number, date, author) | code content
  |         Background color from ColorMapping
  |         Tap to select, highlight selected line
  +-- Divider
  +-- CommitDetailView (bottom panel, ~150px)
        SHA, author, date, full commit message
        Shows selected line's commit, or slider's current commit
```

### TimeMachineViewModel

`@Observable @MainActor` class. Owns:
- `history: FileHistory?`
- `currentIndex: Int` (slider position)
- `currentBlame: BlameResult?`
- `currentCommit: Commit?`
- `selectionAnchor: (commitHash: String, originalLineNumber: Int)?`
- `selectedDisplayLine: Int?` (resolved after each blame load)
- `isLoading: Bool`
- `error: String?`

Key methods:
- `loadHistory()` — called once at startup
- `selectCommit(atIndex:)` — called when slider changes, loads blame, resolves selection
- `selectLine(_:)` — called on line tap, sets anchor and updates detail panel

## Error Handling

```swift
public enum GitTimeMachineError: LocalizedError {
    case notAGitRepository(path: String)
    case fileNotFound(path: String)
    case gitCommandFailed(command: String, exitCode: Int32, stderr: String)
    case parseError(context: String)
    case fileNotInHistory(path: String)
    case gitVersionTooOld(found: String, minimum: String)
}
```

- **Pre-window errors** (bad path, not a repo, git too old): print to stderr, exit 1
- **In-UI errors** (blame load failure): inline error banner, not a crash
- **Prefetch errors**: silently discarded

## Implementation Slices

Each slice delivers new visible functionality and is committed independently.

### Slice 1: Window Opens with File Content

**Delivers:** CLI takes a file path, validates it's in a git repo, opens a window showing
the file's content at HEAD in monospaced text.

- `Package.swift` with all three targets + swift-argument-parser dependency
- Minimal `Commit` model (just what's needed)
- `TimeMachineDataProvider` protocol (just `repositoryRoot` + `fileContent`)
- `GitCLI` actor: `run()` process wrapper, `repositoryRoot`, `fileContent`
- `GitTimeMachineError` enum
- CLI entry point: parse args, validate repo, open `NSWindow` with `NSHostingView`
- Single `TimeMachineView` showing `ScrollView` with monospaced text
- Minimal `TimeMachineViewModel` with file content loading

**Validates:** SPM builds, CLI args work, git interaction works, window appears with content.

### Slice 2: Blame at HEAD with Gutter and Colors

**Delivers:** File content now shows blame annotations — left gutter with line numbers,
dates, authors. Lines are color-coded green by age.

- Full `BlameLine`, `BlameResult` models
- `BlameParser` (parses `--porcelain` output)
- Parser unit tests with fixture data
- Add `blame()` to protocol and `GitCLI`
- `BlameTextView` with `LazyVStack` of `BlameLineRow`
- `GutterView` (line number, date, author)
- `ColorMapping` with green palette
- ViewModel updated to load blame at HEAD

**Validates:** Blame parsing is correct, visual layout works, colors look good.

### Slice 3: Slider to Travel Through Time

**Delivers:** Slider at top navigates through the file's commit history. Dragging loads
blame at different commits. Rename tracking works.

- `FileHistory`, `FileHistoryEntry` models
- `LogParser` (parses `git log --follow` output with rename tracking)
- Parser unit tests (including rename scenarios)
- Add `fileHistory()` to protocol and `GitCLI`
- `CommitSlider` view
- ViewModel gains `currentIndex`, `selectCommit(atIndex:)`, history loading
- Git version check at startup

**Validates:** History loading, rename following, slider drives blame changes.

### Slice 4: Commit Detail Panel + Selection Persistence

**Delivers:** Bottom panel shows commit details. Clicking a blame line shows that line's
originating commit. Selection anchors by identity and persists across slider changes.

- `CommitDetailView` (bottom panel)
- Line tap handler -> sets selection anchor `(commitHash, originalLineNumber)`
- On blame reload: scan for matching anchor, `scrollTo` with `.center`
- Selection clears when anchor not found at current commit
- Two detail panels: current commit (top, always visible) and selected commit (bottom, only when selection exists)

**Validates:** Full interaction model — slide through time, click lines, selection tracked.

### Slice 5: Performance — Caching and Prefetch

**Delivers:** Previously viewed commits load instantly. Adjacent commits are prefetched.
Loading indicator while blame computes.

- `BlameCache` actor (LRU, ~50 entries)
- `GitCLI.blame()` checks cache before spawning process
- Prefetch N-1 and N+1 on slider change
- `ProgressView` while blame loads

**Validates:** Sliding back and forth is snappy. Large files remain usable.

### Slice 6: Keyboard Navigation
- Left/right arrow keys step slider by 1
- Up/down arrow keys scroll blame view
- Page up/down and other common navigation keystrokes (e.g. Command+Up)

### Slice 7: Polish

**Delivers:** Arrow keys step through commits. Error states handled gracefully. UX polish.
- DONE: Dark mode support (white text, darker greens?)
- DONE: App launch shows strange layout temporarily
- DONE: Scrolling: 
  - selected group should remain exactly in place, not drift at all
  - *full* commit group should scroll into view, not just one line at the boundary
- DONE: Performance on large commit counts (e.g. photoshop/sources/UFeatureManager.cpp):
  - **Bug: pipe buffer deadlock in `GitCLI.run()`** — `readDataToEndOfFile()` is called only
    in `terminationHandler`, which fires after the process exits. But `git log --follow` for
    files with 3K+ commits outputs ~750KB+, exceeding the ~64KB macOS pipe buffer. The process
    blocks waiting to write; the termination handler never fires; the app hangs at the loading
    screen indefinitely. Fix: use `readabilityHandler` to drain the pipe continuously while the
    process runs, then read any remaining bytes in `terminationHandler`.
  - DONE: **Parallel preloading** — replace sequential blame-for-all-commits with a `withTaskGroup`
    bounded to 8 concurrent git processes. Speeds up background caching ~8x.
  - DONE: **Remove commit detail preloading** from the preload loop — details are fetched on-demand
    already; preloading them doubles the background work for no visible gain.
  - DONE: **Incremental lifetime bands** — update selection lifetime progressively as blames are
    cached, rather than waiting for 100% preload completion.
- DONE: Show commit hash on second line of gutter. Consider renaming "Jump to Introducing Commit" to "Jump to Commit <Short SHA>"
- DONE: Context menus
  - Copy commit hash
  - Jump to commit
  - View commit on Github
- Tooltips on the gutter to show more info.  
- DONE: Main menu items
  - DONE: Diff against previous version (launch in git difftool)
    - Currently fire-and-forget: if no difftool is configured, nothing visible happens.
      On macOS with Xcode CLT installed git defaults to `opendiff` (FileMerge), which
      covers most developers. If silent failure becomes a problem, watch the process's
      `terminationHandler` and surface stderr via the existing error banner.
- DONE: Handle edge cases: empty files, binary files (warning), files with no history
- DONE: Go to line
- DONE: Search
- Add menu items for go to line and search.
- Fix scrolling with up/down arrows. Next BlameView should scroll fully into view.
- Fix window size persistence (position saves correctly, size does not — NSHostingView overrides restored frame)
- Inline error banner for git failures
- Make real app with CLI that just launches the GUI app

**Validates:** Feels like a real tool, handles edge cases.

### Future features
- Multi-doc support
- DONE: Color the slider for how long the current selection is alive
- Separate commit details for current commit vs. selected section
- Color legend
- Better coloring (non-linear scale)

### Planned architectural evolution

The app currently uses AppKit lifecycle (`ParsableCommand` owns `@main`, creates `NSWindow`
manually, uses `AppDelegate` for menus). The end goal is two separate binaries:

1. **`git-timemachine` CLI** — parses arguments, validates the file/repo, then launches the
   GUI app via `open -a GitTimeMachine.app --args <file>`.
2. **`GitTimeMachine.app`** — a proper SwiftUI `App` with multi-document support, standard
   SwiftUI `.commands {}` menus, and a real `.app` bundle.

**Migration order when the time comes:**

1. **SwiftUI App lifecycle first** — drop `ArgumentParser`, parse `CommandLine.arguments`
   manually, replace `AppDelegate` menu-building with `.commands {}`. This is a prerequisite
   for clean menu management and is independent of bundling.
2. **CLI/GUI split alongside multi-doc** — creating a `.app` bundle is non-trivial with SPM
   (requires Xcode project files, `swift-bundler`, or a build script). Do this when multi-doc
   support is being built, since multi-doc changes the window model anyway.

Menu code written before this migration (in `AppDelegate`) is intentionally minimal and will
be rewritten when step 1 is done. That rewrite is cheap.