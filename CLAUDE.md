# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Test Commands

```bash
swift build                              # Debug build
swift build -c release                   # Release build
swift test                               # Run all tests
swift test --filter BlameParserTests     # Run a single test suite
swift test --filter LogParserTests/tracksRenames  # Run a single test
swift run git-timemachine <file-path>    # Run the app
```

## Architecture

macOS GUI tool (SwiftUI) that shows a file's blame-annotated content at any point in its git history. CLI executable that opens a window — no .app bundle. Three SPM targets: **TimeMachineCore** (models, git operations, caching), **TimeMachineUI** (SwiftUI views + ViewModel), **git-timemachine** (executable entry point).

See `architecture.md` for full details: package structure, protocol boundary, data models, concurrency model, caching, view hierarchy, ViewModel state/methods, scroll architecture, keyboard navigation, color mapping, error handling, and testing strategy.

See `PLAN.md` for the implementation plan and remaining work.

## Claude requirements
- *Always* update `architecture.md` for accuracy after making any change.