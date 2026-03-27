import SwiftUI
import TimeMachineCore

/// A draggable horizontal divider for resizing the detail panel.
private struct DetailDivider: View {
    @Binding var height: CGFloat

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: 1)
            .overlay(
                Rectangle()
                    .fill(Color.clear)
                    .frame(height: 8)
                    .cursor(.resizeUpDown)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                let newHeight = height - value.translation.height
                                height = max(60, min(400, newHeight))
                            }
                    )
            )
    }
}

private extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        onHover { inside in
            if inside { cursor.push() }
            else { NSCursor.pop() }
        }
    }
}

/// Subtle progress bar showing background preload status.
private struct PreloadProgressView: View {
    let completed: Int
    let total: Int

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(completed) / Double(total)
    }

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor).opacity(0.3))
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.5))
                        .frame(width: geo.size.width * fraction)
                        .animation(.linear(duration: 0.2), value: fraction)
                }
            }
            .frame(height: 2)
            Text("Caching history: \(completed)/\(total)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}

private struct KeyboardNavigation: ViewModifier {
    let viewModel: TimeMachineViewModel
    let scrollController: BlameScrollController
    let onOpenGoToLine: () -> Void
    let onOpenSearch: () -> Void
    let onEscape: () -> Void

    func body(content: Content) -> some View {
        content
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow,
                               .home, .end, .escape, .pageUp, .pageDown, .space,
                               KeyEquivalent("l"), KeyEquivalent("f")],
                        action: handleKeyPress)
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        // Keep only user-visible modifiers; macOS injects .numericPad/.function into
        // arrow/navigation keys automatically and those must not affect matching.
        let modifiers = press.modifiers.intersection([.shift, .control, .option, .command])
        switch (press.key, modifiers) {
        // Slider navigation
        case (.leftArrow,  []):
            scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
            viewModel.stepSlider(by: -1)
        case (.rightArrow, []):
            scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
            viewModel.stepSlider(by: 1)
        case (.leftArrow,  .command):
            scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
            viewModel.jumpSliderToStart()
        case (.rightArrow, .command):
            scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
            viewModel.jumpSliderToEnd()
        // Group selection
        case (.upArrow, []):
            let prev = viewModel.selectedGroup
            viewModel.stepGroup(by: -1)
            if let group = viewModel.selectedGroup, group.id != prev?.id {
                scrollController.scrollGroupIntoView(
                    firstRow: group.lines[0].id,
                    lastRow: group.lines[group.lines.count - 1].id,
                    direction: -1
                )
            }
        case (.downArrow, []):
            let prev = viewModel.selectedGroup
            viewModel.stepGroup(by: 1)
            if let group = viewModel.selectedGroup, group.id != prev?.id {
                scrollController.scrollGroupIntoView(
                    firstRow: group.lines[0].id,
                    lastRow: group.lines[group.lines.count - 1].id,
                    direction: 1
                )
            }
        case (.escape,     []):        onEscape()
        // Scroll to top/bottom
        case (.home,       []):        scrollController.scrollToTop()
        case (.end,        []):        scrollController.scrollToBottom()
        case (.upArrow,    .command):  scrollController.scrollToTop()
        case (.downArrow,  .command):  scrollController.scrollToBottom()
        // Page scrolling
        case (.pageUp,     []):        scrollController.pageUp()
        case (.pageDown,   []):        scrollController.pageDown()
        case (.space,      []):        scrollController.pageDown()
        case (.space,      .shift):    scrollController.pageUp()
        case (KeyEquivalent("l"), .command): onOpenGoToLine()
        case (KeyEquivalent("f"), .command): onOpenSearch()
        default: return .ignored
        }
        return .handled
    }
}

public struct TimeMachineView: View {
    @State private var viewModel: TimeMachineViewModel
    @State private var currentDetailHeight: CGFloat = 40
    @State private var currentDetailExpanded: Bool = false
    @State private var selectedDetailHeight: CGFloat = 150
    @State private var selectedDetailExpanded: Bool = true
    @State private var scrollController = BlameScrollController()
    @State private var showFindBar: Bool = false
    @State private var findBarMode: FindBarMode = .goToLine
    @State private var pulseLineId: Int? = nil
    @State private var scrollerStyle: NSScroller.Style = NSScroller.preferredScrollerStyle
    @FocusState private var isViewFocused: Bool

    private var scrollBarTrailingOffset: CGFloat {
        scrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            : 0
    }
    private let fontConfig: FontConfig

    public init(provider: TimeMachineDataProvider, fileURL: URL, fontConfig: FontConfig = FontConfig()) {
        _viewModel = State(initialValue: TimeMachineViewModel(
            provider: provider,
            fileURL: fileURL
        ))
        self.fontConfig = fontConfig
    }

    public init(viewModel: TimeMachineViewModel, fontConfig: FontConfig = FontConfig()) {
        _viewModel = State(initialValue: viewModel)
        self.fontConfig = fontConfig
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let history = viewModel.history {
                CommitSlider(
                    currentIndex: $viewModel.currentIndex,
                    maxIndex: history.sliderMaxIndex,
                    selectionLifetime: viewModel.selectionLifetime,
                    onChange: { index in
                        scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
                        viewModel.sliderChanged(to: index)
                    }
                )
                if viewModel.isPreloading {
                    PreloadProgressView(
                        completed: viewModel.preloadCompleted,
                        total: viewModel.preloadTotal
                    )
                }

                // Current commit detail (always visible when history loaded)
                if let commit = viewModel.currentDetailCommit {
                    Divider()
                    CommitDetailView(
                        commit: commit,
                        githubRepoURL: viewModel.githubRepoURL,
                        isExpanded: $currentDetailExpanded,
                        panelHeight: $currentDetailHeight
                    )
                    .frame(height: currentDetailExpanded ? currentDetailHeight : nil)
                    if currentDetailExpanded {
                        DetailDivider(height: $currentDetailHeight)
                    } else {
                        Divider()
                    }
                } else {
                    Divider()
                }
            }

            VStack(spacing: 0) {
                if let blame = viewModel.blame {
                    BlameTextView(
                        blame: blame,
                        font: fontConfig.font,
                        rowHeight: fontConfig.size + 6,
                        selectedGroupId: viewModel.selectedGroup?.id,
                        scrollToLine: viewModel.shouldScrollToSelection ? viewModel.selectedDisplayLine : nil,
                        scrollController: scrollController,
                        githubRepoURL: viewModel.githubRepoURL,
                        pulseLineId: pulseLineId,
                        searchMatches: viewModel.searchMatches,
                        currentSearchMatchIndex: viewModel.currentSearchMatchIndex,
                        onLineTap: { line in viewModel.selectLine(line) },
                        onRightClickSelect: { line in viewModel.selectLineForContextMenu(line) },
                        onJumpToCommit: { hash in
                            scrollController.captureSelectionViewportY(anchorLine: viewModel.selectedDisplayLine)
                            viewModel.jumpToCommit(hash)
                        },
                        onScrollComplete: { viewModel.shouldScrollToSelection = false }
                    )
                } else if viewModel.isLoading || viewModel.isBlameLoading {
                    ZStack {
                        if let stale = viewModel.staleBlame {
                            BlameTextView(
                                blame: stale,
                                font: fontConfig.font,
                                rowHeight: fontConfig.size + 6,
                                selectedGroupId: nil,
                                scrollToLine: nil,
                                githubRepoURL: nil,
                                onLineTap: { _ in },
                                onRightClickSelect: { _ in },
                                onJumpToCommit: { _ in },
                                onScrollComplete: {}
                            )
                            .opacity(0.3)
                        }
                        ProgressView(viewModel.loadingMessage ?? "Loading…")
                    }
                } else if let error = viewModel.error {
                    Spacer()
                    Text(error)
                        .foregroundStyle(.red)
                        .padding()
                    Spacer()
                }

            }
            .overlay(alignment: .topTrailing) {
                if showFindBar {
                    FindBarView(
                        mode: findBarMode,
                        totalLines: viewModel.blame?.lines.count ?? 0,
                        onGoToLine: { lineNumber in
                            scrollController.scrollToLine(lineNumber)
                            pulseLineId = lineNumber
                            Task {
                                try? await Task.sleep(for: .milliseconds(700))
                                pulseLineId = nil
                            }
                        },
                        initialSearchQuery: viewModel.lastSearchQuery,
                        onSearchQueryChange: { query in
                            viewModel.updateSearchQuery(query)
                        },
                        searchMatchCount: viewModel.searchMatches.count,
                        currentSearchMatchIndex: viewModel.currentSearchMatchIndex,
                        onPreviousMatch: { viewModel.previousSearchMatch() },
                        onNextMatch: { viewModel.nextSearchMatch() },
                        onDismiss: {
                            withAnimation(.easeIn(duration: 0.15)) {
                                showFindBar = false
                            }
                            viewModel.clearSearchHighlights()
                            isViewFocused = true
                        }
                    )
                    .padding(.trailing, scrollBarTrailingOffset)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
                }
            }
            .onChange(of: viewModel.searchScrollTrigger) { _, _ in
                let idx = viewModel.currentSearchMatchIndex
                guard idx >= 0, idx < viewModel.searchMatches.count else { return }
                scrollController.scrollToLine(viewModel.searchMatches[idx].lineId)
            }

            // Selected commit detail (only when a blame group is selected)
            if let commit = viewModel.selectedDetailCommit, viewModel.selectedGroup != nil {
                VStack(spacing: 0) {
                    DetailDivider(height: $selectedDetailHeight)
                    CommitDetailView(
                        commit: commit,
                        githubRepoURL: viewModel.githubRepoURL,
                        isExpanded: $selectedDetailExpanded,
                        panelHeight: $selectedDetailHeight
                    )
                    .frame(height: selectedDetailExpanded ? selectedDetailHeight : nil)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.85), value: viewModel.selectedGroup == nil)
        .frame(minWidth: 800, minHeight: 600)
        .focusable()
        .focusEffectDisabled()
        .focused($isViewFocused)
        .focusedValue(\.timeMachineViewModel, viewModel)
        .focusedValue(\.timeMachineViewActions, TimeMachineViewActions(
            openSearch: {
                findBarMode = .search
                viewModel.rerunSearchSilently()
                withAnimation(.easeOut(duration: 0.2)) { showFindBar = true }
            },
            openGoToLine: {
                findBarMode = .goToLine
                viewModel.clearSearchHighlights()
                withAnimation(.easeOut(duration: 0.2)) { showFindBar = true }
            },
            findNext: { viewModel.nextSearchMatch() },
            findPrevious: { viewModel.previousSearchMatch() }
        ))
        .navigationTitle(viewModel.fileName)
        .modifier(KeyboardNavigation(
            viewModel: viewModel,
            scrollController: scrollController,
            onOpenGoToLine: {
                findBarMode = .goToLine
                viewModel.clearSearchHighlights()
                withAnimation(.easeOut(duration: 0.2)) {
                    showFindBar = true
                }
            },
            onOpenSearch: {
                findBarMode = .search
                viewModel.rerunSearchSilently()
                withAnimation(.easeOut(duration: 0.2)) {
                    showFindBar = true
                }
            },
            onEscape: {
                if showFindBar {
                    withAnimation(.easeIn(duration: 0.15)) { showFindBar = false }
                    viewModel.clearSearchHighlights()
                    isViewFocused = true
                } else {
                    viewModel.clearSelection()
                }
            }
        ))
        .task {
            await viewModel.validateAndLoad()
            isViewFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
            scrollerStyle = NSScroller.preferredScrollerStyle
        }
    }
}
