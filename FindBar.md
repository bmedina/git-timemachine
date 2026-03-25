# Find Bar — Plan & Implementation

## Overview

A floating overlay bar anchored flush to the top-right corner of the blame content area.
Animated slide-down + fade-in on open; slide-up + fade-out on close.
Shared UI for multiple modes — go-to-line done, text search coming next.

**Keyboard shortcuts:**
| Shortcut | Action |
|----------|--------|
| `Cmd+L` | Open go-to-line |
| `Cmd+F` | Open search *(Slice 2)* |
| `Escape` | Dismiss find bar (or clear selection if bar is closed) |

---

## Design Decisions

### Single `FindBarView` with mode enum
Both go-to-line and search share one overlay component (`FindBarMode` enum). Opening one
mode while the other is active swaps content in-place. This avoids duplicated overlay
boilerplate and matches VS Code's approach.

### Scroll bar awareness
`TimeMachineView` reads `NSScroller.preferredScrollerStyle` at startup and listens for
`preferredScrollerStyleDidChangeNotification`. When legacy (always-visible) scroll bars are
active, the bar is inset by `NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)`
so it doesn't overlap the scroll bar.

### Pulse highlight
Target line flashes yellow after a go-to-line jump. `pulseLineId: Int?` flows from
`TimeMachineView` → `BlameTextView` → `BlameLineRow`. Each row holds `@State var pulseOpacity`
and drives its own fade-out via `withAnimation` in `.onChange(of: isPulsing)` — this avoids
relying on animation transaction propagation through `LazyVStack`.

### Escape handling
`KeyboardNavigation` owns all `Escape` handling via an `onEscape` closure. `TimeMachineView`
dismisses the find bar if open, otherwise clears selection. This works regardless of SwiftUI
focus state inside the overlay.

---

## Implementation Slices

### ✅ Slice 1 — Go-to-line (complete)
- `FindBarView` shell: floating overlay, slide animation, `Cmd+L` shortcut
- Type a line number (1–N), Enter/Go scrolls there centered in viewport
- Yellow pulse highlight fades out on target line
- Escape dismisses; returns focus to main view
- Scroll bar offset so bar never overlaps the scroll bar

### Slice 2 — Search bar + match counting
- Add `.search` case to `FindBarMode`; `Cmd+F` opens it
- Search state in `TimeMachineViewModel`:
  - `searchQuery: String`
  - `searchMatches: [(lineIndex: Int, range: Range<String.Index>)]`
  - `currentMatchIndex: Int`
- Debounced (~100ms) case-insensitive substring scan across all `blame.lines`
- Match count label: "3 of 17" / "No results"
- Chevron up/down buttons for next/previous match
- Scroll to first match on open; scroll to current match on nav
- `Cmd+F` while bar is already open re-focuses the text field

### Slice 3 — In-row match highlighting
- `BlameLineRow` gains `searchHighlights: [Range<String.Index>]` and `isCurrentMatch: Bool`
- Code content `Text` built by splitting line at match ranges and concatenating styled fragments:
  - All matches: `Color.yellow.opacity(0.3)` background
  - Current match: `Color.orange.opacity(0.5)` background
- No highlighting when `searchQuery` is empty (zero overhead on normal use)
- `BlameTextView` receives match data from ViewModel and passes computed highlights per row

### Slice 4 — Search keyboard polish
- `Enter` / `Shift+Enter` in the search field → next / previous match
- Wrap-around at end/start of match list
- "No results" visual state (red tint on text field)
- Pressing `Cmd+L` while search is open switches mode in-place
- Pressing `Cmd+F` while go-to-line is open switches mode in-place
