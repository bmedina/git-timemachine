import SwiftUI
import TimeMachineCore

// MARK: - RightClickHandler

/// Transparent NSView that fires a callback on rightMouseDown, before the context menu appears.
private struct RightClickHandler: NSViewRepresentable {
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> RightClickNSView { RightClickNSView() }

    func updateNSView(_ nsView: RightClickNSView, context: Context) {
        nsView.onRightClick = onRightClick
    }

    class RightClickNSView: NSView {
        var onRightClick: (() -> Void)?
        override func rightMouseDown(with event: NSEvent) {
            onRightClick?()
            super.rightMouseDown(with: event)
        }
    }
}

// MARK: - BlameLineRow

struct BlameLineRow: View {
    let line: BlameLine
    let annotation: GutterAnnotation
    let showSeparator: Bool
    let dateRange: ClosedRange<Date>
    let font: Font
    let isSelected: Bool
    let isPulsing: Bool
    let githubRepoURL: URL?
    let searchHighlights: [Range<String.Index>]
    let currentMatchRange: Range<String.Index>?
    let onTap: () -> Void
    let onRightClickSelect: () -> Void
    let onJumpToCommit: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var pulseOpacity: Double = 0

    private var contentText: Text {
        guard !searchHighlights.isEmpty else { return Text(line.content) }
        let str = line.content
        var attrString = AttributedString(str)
        for range in searchHighlights {
            let color: Color = (range == currentMatchRange)
                ? Color.orange.opacity(0.5)
                : Color.yellow.opacity(0.3)
            let startOffset = str.distance(from: str.startIndex, to: range.lowerBound)
            let endOffset = str.distance(from: str.startIndex, to: range.upperBound)
            let attrLower = attrString.index(attrString.startIndex, offsetByCharacters: startOffset)
            let attrUpper = attrString.index(attrString.startIndex, offsetByCharacters: endOffset)
            attrString[attrLower..<attrUpper].swiftUI.backgroundColor = color
        }
        return Text(attrString)
    }

    var body: some View {
        HStack(spacing: 0) {
            GutterView(
                lineNumber: line.id,
                annotation: annotation,
                font: font
            )
            .fixedSize()

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 4)

            contentText
                .font(font)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(
            ZStack {
                isSelected
                    ? Color.accentColor.opacity(0.25)
                    : ColorMapping.backgroundColor(for: line.authorDate, in: dateRange, colorScheme: colorScheme)
                Color.yellow.opacity(pulseOpacity)
                RightClickHandler(onRightClick: onRightClickSelect)
            }
        )
        .onAppear {
            if isPulsing { pulseOpacity = 0.45 }
        }
        .onChange(of: isPulsing) { _, newValue in
            if newValue {
                pulseOpacity = 0.45
            } else {
                withAnimation(.easeOut(duration: 0.5)) {
                    pulseOpacity = 0
                }
            }
        }
        .overlay(alignment: .top) {
            if showSeparator {
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(height: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .contextMenu {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(line.commitHash, forType: .string)
            } label: {
                Label("Copy Full Commit SHA", systemImage: "doc.on.clipboard")
            }
            Button {
                onJumpToCommit(line.commitHash)
            } label: {
                Label("Jump to Introducing Commit", systemImage: "slider.horizontal.3")
            }
            if let base = githubRepoURL {
                let url = GitHubURL.commitURL(repoWebURL: base, sha: line.commitHash)
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("View Commit on GitHub", systemImage: "safari")
                }
            }
        }
    }
}

// MARK: - BlameRow

/// A flattened row for the blame view.
private struct BlameRow: Identifiable {
    let id: Int  // line.id (1-based line number)
    let line: BlameLine
    let annotation: GutterAnnotation
    let showSeparator: Bool
    let groupId: Int

    static func flatten(_ groups: [BlameGroup], githubRepoURL: URL?) -> [BlameRow] {
        var rows: [BlameRow] = []
        for group in groups {
            for (index, line) in group.lines.enumerated() {
                let annotation: GutterAnnotation
                switch index {
                case 0:
                    annotation = .dateAndAuthor(date: line.authorDate, author: line.author)
                case 1:
                    annotation = .commitHash(String(line.commitHash.prefix(8)), githubURL: githubRepoURL.map {
                        GitHubURL.commitURL(repoWebURL: $0, sha: line.commitHash)
                    })
                default:
                    annotation = .none
                }
                rows.append(BlameRow(
                    id: line.id,
                    line: line,
                    annotation: annotation,
                    showSeparator: index == 0 && group.id > 0,
                    groupId: group.id
                ))
            }
        }
        return rows
    }
}

// MARK: - BlameScrollController

/// View-layer object for dispatching scroll commands to BlameTextView.
@Observable
class BlameScrollController {
    enum Command: Equatable {
        case top
        case bottom
        case scrollTo(row: Int, anchor: UnitPointKey)
        case scrollToOffset(CGFloat)
    }

    /// Wrapper to make UnitPoint Equatable for the Command enum.
    enum UnitPointKey: Equatable {
        case top, bottom, center, none
        var unitPoint: UnitPoint? {
            switch self {
            case .top: .top
            case .bottom: .bottom
            case .center: .center
            case .none: nil
            }
        }
    }

    fileprivate(set) var pending: (command: Command, seq: Int)?
    private var seq = 0

    /// Approximate row ID currently at the top of the viewport.
    var currentAnchorRow: Int = 1
    /// Total number of rows in the blame view.
    var totalRows: Int = 0
    /// Estimated number of rows visible in the viewport.
    var visibleRows: Int = 30

    /// Current scroll offset in pixels, kept up-to-date by BlameTextView.
    var scrollOffset: CGFloat = 0
    /// Row height in pixels, set once by BlameTextView.
    var rowHeight: CGFloat = 18
    /// Actual viewport height in pixels, kept up-to-date by BlameTextView.
    var viewportHeight: CGFloat = 0
    /// Viewport-relative Y position of the selected group, captured just before a
    /// commit switch. Consumed by BlameTextView after the new scroll is applied.
    var capturedViewportY: CGFloat? = nil

    /// Call this just before triggering any commit switch while a group is selected.
    /// Records where the anchor line sits within the viewport so the scroll can be
    /// restored once the new blame loads.
    func captureSelectionViewportY(anchorLine: Int?) {
        guard let anchorLine, anchorLine > 0 else {
            capturedViewportY = nil
            return
        }
        let lineY = CGFloat(anchorLine - 1) * rowHeight
        capturedViewportY = lineY - scrollOffset
    }

    func scrollToLine(_ row: Int) {
        let clamped = max(1, min(row, totalRows))
        currentAnchorRow = clamped
        emit(.scrollTo(row: clamped, anchor: .center))
    }

    func scrollToTop() {
        currentAnchorRow = 1
        emit(.top)
    }

    func scrollToBottom() {
        currentAnchorRow = max(1, totalRows - visibleRows + 1)
        emit(.bottom)
    }

    func pageDown() {
        let target = min(currentAnchorRow + visibleRows, totalRows)
        currentAnchorRow = target
        emit(.scrollTo(row: target, anchor: .top))
    }

    func pageUp() {
        let target = max(1, currentAnchorRow - visibleRows)
        currentAnchorRow = target
        emit(.scrollTo(row: target, anchor: .top))
    }

    /// Scrolls the minimum amount so that the entire group [firstRow, lastRow] is visible.
    /// If the group is taller than the viewport:
    ///   direction < 0 (up)   → puts firstRow at the top
    ///   direction > 0 (down) → puts lastRow at the bottom
    func scrollGroupIntoView(firstRow: Int, lastRow: Int, direction: Int) {
        guard viewportHeight > 0 else { return }
        let firstY = CGFloat(firstRow - 1) * rowHeight
        let lastBottom = CGFloat(lastRow) * rowHeight
        let groupHeight = lastBottom - firstY
        let currentTop = scrollOffset
        let currentBottom = scrollOffset + viewportHeight

        let newOffset: CGFloat
        if groupHeight <= viewportHeight {
            if firstY >= currentTop && lastBottom <= currentBottom {
                return  // already fully visible
            } else if firstY < currentTop {
                newOffset = firstY
            } else {
                newOffset = lastBottom - viewportHeight
            }
        } else {
            newOffset = direction < 0 ? firstY : lastBottom - viewportHeight
        }
        emit(.scrollToOffset(max(0, newOffset)))
    }

    /// Update the anchor without scrolling (e.g. when selection-driven scroll happens).
    func setAnchor(_ row: Int) {
        currentAnchorRow = max(1, min(row, totalRows))
    }

    private func emit(_ command: Command) {
        seq += 1
        pending = (command, seq)
    }
}

// MARK: - BlameTextView

struct BlameTextView: View {
    let blame: BlameResult
    let font: Font
    let rowHeight: CGFloat
    let selectedGroupId: Int?
    let scrollToLine: Int?
    var scrollController: BlameScrollController?
    var githubRepoURL: URL?
    var pulseLineId: Int? = nil
    var searchMatches: [SearchMatch] = []
    var currentSearchMatchIndex: Int = -1
    let onLineTap: (BlameLine) -> Void
    let onRightClickSelect: (BlameLine) -> Void
    let onJumpToCommit: (String) -> Void
    let onScrollComplete: () -> Void

    @State private var scrollPos: ScrollPosition = .init(y: 0)

    var body: some View {
        let rows = BlameRow.flatten(blame.groups, githubRepoURL: githubRepoURL)
        let dateRange = blame.dateRange
        // Build a per-lineId lookup for highlights (only when a search is active).
        let highlightsByLine: [Int: [Range<String.Index>]] = searchMatches.isEmpty ? [:] : {
            var dict: [Int: [Range<String.Index>]] = [:]
            for match in searchMatches {
                dict[match.lineId, default: []].append(match.range)
            }
            return dict
        }()
        let currentMatchLineId: Int? = (currentSearchMatchIndex >= 0 && currentSearchMatchIndex < searchMatches.count)
            ? searchMatches[currentSearchMatchIndex].lineId : nil
        let currentMatchRange: Range<String.Index>? = (currentSearchMatchIndex >= 0 && currentSearchMatchIndex < searchMatches.count)
            ? searchMatches[currentSearchMatchIndex].range : nil
        GeometryReader { geo in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        BlameLineRow(
                            line: row.line,
                            annotation: row.annotation,
                            showSeparator: row.showSeparator,
                            dateRange: dateRange,
                            font: font,
                            isSelected: row.groupId == selectedGroupId,
                            isPulsing: row.id == pulseLineId,
                            githubRepoURL: githubRepoURL,
                            searchHighlights: highlightsByLine[row.id] ?? [],
                            currentMatchRange: row.id == currentMatchLineId ? currentMatchRange : nil,
                            onTap: { onLineTap(row.line) },
                            onRightClickSelect: { onRightClickSelect(row.line) },
                            onJumpToCommit: onJumpToCommit
                        )
                        .id(row.id)
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, newY in
                scrollController?.scrollOffset = max(0, newY)
            }
            .scrollPosition($scrollPos)
            .onAppear {
                updateMetrics(viewHeight: geo.size.height, rowCount: rows.count)
                if let lineId = scrollToLine {
                    applyRestoredScroll(to: lineId)
                    onScrollComplete()
                }
            }
            .onChange(of: geo.size.height) {
                updateMetrics(viewHeight: geo.size.height, rowCount: rows.count)
            }
            .onChange(of: rows.count) {
                updateMetrics(viewHeight: geo.size.height, rowCount: rows.count)
            }
            .onChange(of: scrollToLine) { _, newLine in
                guard let newLine else { return }
                applyRestoredScroll(to: newLine)
                scrollController?.setAnchor(newLine)
                onScrollComplete()
            }
            .onChange(of: scrollController?.pending?.seq) {
                guard let command = scrollController?.pending?.command else { return }
                switch command {
                case .top:
                    scrollPos = ScrollPosition(y: 0)
                case .bottom:
                    let maxOffset = max(0, CGFloat(rows.count) * rowHeight - geo.size.height)
                    scrollPos = ScrollPosition(y: maxOffset)
                case .scrollTo(let row, let anchorKey):
                    let clampedRow = max(rows.first?.id ?? 1, min(row, rows.last?.id ?? 1))
                    let rowY = CGFloat(clampedRow - 1) * rowHeight
                    let offset: CGFloat
                    if anchorKey == .center {
                        offset = max(0, rowY - (geo.size.height - rowHeight) / 2)
                    } else {
                        offset = rowY
                    }
                    scrollPos = ScrollPosition(y: offset)
                case .scrollToOffset(let offset):
                    scrollPos = ScrollPosition(y: offset)
                }
            }
        }
    }

    /// Applies the scroll position captured before the commit switch.
    /// If no position was captured (no selection, or no prior capture), does nothing.
    private func applyRestoredScroll(to newLine: Int) {
        guard let viewportY = scrollController?.capturedViewportY else { return }
        let lineY = CGFloat(newLine - 1) * rowHeight
        let targetOffset = max(0, lineY - viewportY)
        scrollPos = ScrollPosition(y: targetOffset)
        scrollController?.capturedViewportY = nil
    }

    private func updateMetrics(viewHeight: CGFloat, rowCount: Int) {
        guard let controller = scrollController else { return }
        controller.totalRows = rowCount
        controller.rowHeight = rowHeight
        controller.viewportHeight = viewHeight
        let estimated = max(1, Int(viewHeight / rowHeight))
        controller.visibleRows = estimated
    }
}
