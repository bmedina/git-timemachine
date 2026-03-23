import SwiftUI
import TimeMachineCore

public struct TimeMachineView: View {
    @State private var viewModel: TimeMachineViewModel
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
                Divider()
            }

            if let blame = viewModel.blame {
                BlameTextView(
                    blame: blame,
                    font: fontConfig.font,
                    selectedDisplayLine: viewModel.selectedDisplayLine,
                    onLineTap: { line in viewModel.selectLine(line) }
                )
            } else if viewModel.isLoading || viewModel.isBlameLoading {
                ZStack {
                    if let stale = viewModel.staleBlame {
                        BlameTextView(
                            blame: stale,
                            font: fontConfig.font,
                            selectedDisplayLine: nil,
                            onLineTap: { _ in }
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

            if let commit = viewModel.detailCommit {
                Divider()
                CommitDetailView(commit: commit)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .navigationTitle(viewModel.fileName)
        .task {
            await viewModel.loadHistory()
        }
    }
}
