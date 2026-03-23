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
            if viewModel.isLoading {
                Spacer()
                ProgressView("Loading…")
                Spacer()
            } else if let error = viewModel.error {
                Spacer()
                Text(error)
                    .foregroundStyle(.red)
                    .padding()
                Spacer()
            } else {
                ScrollView([.horizontal, .vertical]) {
                    Text(viewModel.fileContent)
                        .font(fontConfig.font)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .navigationTitle(viewModel.fileName)
        .task {
            await viewModel.loadContent()
        }
    }
}
