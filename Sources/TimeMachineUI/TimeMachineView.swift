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

public struct TimeMachineView: View {
    @State private var viewModel: TimeMachineViewModel
    @State private var detailHeight: CGFloat = 100
    @State private var scrollController = BlameScrollController()
    @FocusState private var isViewFocused: Bool
    private let fontConfig: FontConfig

    public init(provider: TimeMachineDataProvider, filePath: String, repoRoot: String, fontConfig: FontConfig = FontConfig()) {
        _viewModel = State(initialValue: TimeMachineViewModel(
            provider: provider,
            filePath: filePath,
            repoRoot: repoRoot
        ))
        self.fontConfig = fontConfig
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let history = viewModel.history {
                CommitSlider(
                    currentIndex: $viewModel.currentIndex,
                    maxIndex: history.sliderMaxIndex,
                    commitSummary: viewModel.currentCommit?.summary ?? "",
                    commitDate: viewModel.currentCommitDate,
                    onChange: { index in
                        viewModel.sliderChanged(to: index)
                    }
                )
                if viewModel.isPreloading {
                    PreloadProgressView(
                        completed: viewModel.preloadCompleted,
                        total: viewModel.preloadTotal
                    )
                }
                Divider()
            }

            VStack(spacing: 0) {
                if let blame = viewModel.blame {
                    BlameTextView(
                        blame: blame,
                        font: fontConfig.font,
                        selectedGroupId: viewModel.selectedGroupId,
                        scrollToLine: viewModel.shouldScrollToSelection ? viewModel.selectedDisplayLine : nil,
                        scrollController: scrollController,
                        onLineTap: { line in viewModel.selectLine(line) },
                        onScrollComplete: { viewModel.shouldScrollToSelection = false }
                    )
                } else if viewModel.isLoading || viewModel.isBlameLoading {
                    ZStack {
                        if let stale = viewModel.staleBlame {
                            BlameTextView(
                                blame: stale,
                                font: fontConfig.font,
                                selectedGroupId: nil,
                                scrollToLine: nil,
                                onLineTap: { _ in },
                                onScrollComplete: {}
                            )
                            .opacity(0.3)
                        }
                        ProgressView("Loading…")
                    }
                } else if let error = viewModel.error {
                    Spacer()
                    Text(error)
                        .foregroundStyle(.red)
                        .padding()
                    Spacer()
                }

                if viewModel.selectionMissing {
                    HStack(spacing: 4) {
                        Image(systemName: "info.circle")
                        Text("Selected line is not present at this commit")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }

            if let commit = viewModel.detailCommit {
                DetailDivider(height: $detailHeight)
                CommitDetailView(commit: commit)
                    .frame(height: detailHeight)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .focusable()
        .focusEffectDisabled()
        .focused($isViewFocused)
        .navigationTitle(viewModel.fileName)
        .onKeyPress(.leftArrow) {
            viewModel.stepSlider(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            viewModel.stepSlider(by: 1)
            return .handled
        }
        .onKeyPress(.escape) {
            viewModel.clearSelection()
            return .handled
        }
        .onKeyPress(.upArrow) {
            viewModel.stepGroup(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            viewModel.stepGroup(by: 1)
            return .handled
        }
        .onKeyPress(.home) {
            scrollController.scrollToTop()
            return .handled
        }
        .onKeyPress(.end) {
            scrollController.scrollToBottom()
            return .handled
        }
        .task {
            await viewModel.loadHistory()
            isViewFocused = true
        }
    }
}
