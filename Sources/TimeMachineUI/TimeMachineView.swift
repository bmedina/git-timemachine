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
                        Task {
                            await viewModel.selectCommit(atIndex: index)
                        }
                    }
                )
                Divider()
            }

            if viewModel.isLoading && viewModel.blame == nil {
                Spacer()
                ProgressView("Loading…")
                Spacer()
            } else if let error = viewModel.error, viewModel.blame == nil {
                Spacer()
                Text(error)
                    .foregroundStyle(.red)
                    .padding()
                Spacer()
            } else if let blame = viewModel.blame {
                BlameTextView(blame: blame, font: fontConfig.font)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .navigationTitle(viewModel.fileName)
        .task {
            await viewModel.loadHistory()
        }
    }
}
