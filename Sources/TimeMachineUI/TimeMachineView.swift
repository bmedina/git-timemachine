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
                BlameTextView(blame: blame, font: fontConfig.font)
            } else if viewModel.isLoading || viewModel.isBlameLoading {
                ZStack {
                    if let stale = viewModel.staleBlame {
                        BlameTextView(blame: stale, font: fontConfig.font)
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
        }
        .frame(minWidth: 800, minHeight: 600)
        .navigationTitle(viewModel.fileName)
        .task {
            await viewModel.loadHistory()
        }
    }
}
