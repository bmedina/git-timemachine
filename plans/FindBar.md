# Find Bar — Plan & Implementation

## Overview

A floating overlay bar anchored flush to the top-right corner of the blame content area.
Animated slide-down + fade-in on open; slide-up + fade-out on close.
Shared UI for multiple modes — go-to-line and search both done.

**Keyboard shortcuts:**
| Shortcut | Action |
|----------|--------|
| `Cmd+L` | Open go-to-line |
| `Cmd+F` | Open search |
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

### Search query persistence across close/re-open
On dismiss (close button, Escape from TextField, or Escape from the main view while the bar is
open), `clearSearchHighlights()` is called instead of `updateSearchQuery("")`. This zeroes
`searchMatches` and `currentSearchMatchIndex` (removing visual highlights) but leaves
`searchQuery` intact. When the bar re-opens, `initialSearchQuery` is the preserved term,
`onAppear` sets `searchInput` to it, `onChange` fires `updateSearchQuery(same value)`, but the
`guard query != searchQuery` short-circuit prevents a new search and scroll. The user sees
their last term in the field and can press Enter/chevrons to navigate from where they left off.

### Search highlight clearing
`TimeMachineView` calls `viewModel.clearSearchHighlights()` in three places: `onDismiss` (close
button or Escape from within the TextField), `onEscape` (Escape from the main view while the
bar is open), and `onOpenGoToLine` (switching to go-to-line mode). This ensures highlights
disappear immediately whenever the user leaves search mode, while the query string is preserved.

### Mode-switch focus
When the find bar is already visible and the mode changes, `.onAppear` does not re-fire.
`FindBarView` uses `.onChange(of: mode)` with `Task { @MainActor in isInputFocused = true }`
to re-focus the new TextField. The `Task` is necessary because the mode switch swaps which
TextField is in the view hierarchy; a synchronous assignment would target the old field before
SwiftUI renders the new one.

---

## Implementation Slices

### ✅ Slice 1 — Go-to-line (complete)
- `FindBarView` shell: floating overlay, slide animation, `Cmd+L` shortcut
- Type a line number (1–N), Enter/Go scrolls there centered in viewport
- Yellow pulse highlight fades out on target line
- Escape dismisses; returns focus to main view
- Scroll bar offset so bar never overlaps the scroll bar

### ✅ Slice 2 — Search bar + match counting (complete)
- `.search` case added to `FindBarMode`; `Cmd+F` opens it
- Search state in `TimeMachineViewModel`:
  - `searchQuery: String`
  - `searchMatches: [SearchMatch]` — each holds `lineId: Int` and `range: Range<String.Index>`
  - `currentSearchMatchIndex: Int` (0-based; -1 if no matches)
  - `searchScrollTrigger: Int` — incremented on each scroll-worthy change; observed by `TimeMachineView`
- Debounced (~100ms) case-insensitive substring scan across all `blame.lines`; all occurrences per line
- Match count label: "3 of 17" / "No results" (red); hidden when query is empty
- Chevron up/down buttons for next/previous match (wrap-around)
- Scrolls to current match via `BlameScrollController`; re-runs search on every blame load
- Prior query is restored when bar re-opens; no auto-scroll until user navigates
- `SearchMatch.range` stored now for use in Slice 3 highlighting

### ✅ Slice 3 — In-row match highlighting (complete)
- `BlameLineRow` gains `searchHighlights: [Range<String.Index>]` and `currentMatchRange: Range<String.Index>?`
- Content rendered as `Text(AttributedString)` with `swiftUI.backgroundColor`:
  - All matches: `Color.yellow.opacity(0.3)`
  - Current match: `Color.orange.opacity(0.5)`
- `BlameTextView` builds a `[lineId: [ranges]]` dict and passes per-row data to each row
- No highlighting when query is empty (zero overhead on normal use)
- Highlights clear immediately on dismiss, Escape, or switch to go-to-line

### Slice 4 — Search keyboard polish
- ✅ `Enter` in the search field → next match (done in Slice 2)
- ✅ `Cmd+L` / `Cmd+F` switch mode in-place with correct focus (done + fixed)
- `Shift+Enter` in the search field → previous match
- "No results" red tint on the text field itself (match count label already turns red)
