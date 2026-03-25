import SwiftUI

// MARK: - FindBarMode

enum FindBarMode {
    case goToLine
    case search
}

// MARK: - FindBarView

/// Floating overlay bar for go-to-line and text search.
/// Anchored to the top-right of the blame content area.
struct FindBarView: View {
    let mode: FindBarMode
    // go-to-line
    let totalLines: Int
    let onGoToLine: (Int) -> Void
    // search
    let initialSearchQuery: String
    let onSearchQueryChange: (String) -> Void
    let searchMatchCount: Int
    let currentSearchMatchIndex: Int  // 0-based; -1 if no matches
    let onPreviousMatch: () -> Void
    let onNextMatch: () -> Void
    // common
    let onDismiss: () -> Void

    @State private var goToLineInput: String = ""
    @State private var searchInput: String = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            switch mode {
            case .goToLine:
                goToLineContent
            case .search:
                searchContent
            }
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.small)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.regularMaterial)
        .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
        .onAppear {
            searchInput = initialSearchQuery
            isInputFocused = true
        }
        .onChange(of: mode) {
            Task { @MainActor in isInputFocused = true }
        }
    }

    @ViewBuilder
    private var goToLineContent: some View {
        TextField("Go to line (1–\(max(1, totalLines)))", text: $goToLineInput)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .frame(width: 160)
            .focused($isInputFocused)
            .onSubmit { commitGoToLine() }
            .onKeyPress(.escape) {
                onDismiss()
                return .handled
            }

        Button("Go", action: commitGoToLine)
            .buttonStyle(.borderless)
            .foregroundStyle(targetGoToLine != nil ? Color.primary : Color.secondary)
            .disabled(targetGoToLine == nil)
    }

    @ViewBuilder
    private var searchContent: some View {
        TextField("Search", text: $searchInput)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .frame(width: 180)
            .focused($isInputFocused)
            .onSubmit { onNextMatch() }
            .onChange(of: searchInput) { _, new in
                onSearchQueryChange(new)
            }
            .onKeyPress(.escape) {
                onDismiss()
                return .handled
            }

        Text(matchCountLabel)
            .font(.system(size: 12))
            .foregroundStyle(searchInput.isEmpty ? Color.clear : (searchMatchCount == 0 ? Color.red : Color.secondary))
            .frame(minWidth: 55, alignment: .leading)

        Button {
            onPreviousMatch()
        } label: {
            Image(systemName: "chevron.up")
                .imageScale(.small)
        }
        .buttonStyle(.borderless)
        .disabled(searchMatchCount == 0)
        .help("Previous match (Shift+Return)")

        Button {
            onNextMatch()
        } label: {
            Image(systemName: "chevron.down")
                .imageScale(.small)
        }
        .buttonStyle(.borderless)
        .disabled(searchMatchCount == 0)
        .help("Next match (Return)")
    }

    private var matchCountLabel: String {
        if searchInput.isEmpty { return "" }
        if searchMatchCount == 0 { return "No results" }
        return "\(currentSearchMatchIndex + 1) of \(searchMatchCount)"
    }

    private var targetGoToLine: Int? {
        guard let n = Int(goToLineInput.trimmingCharacters(in: .whitespaces)),
              n >= 1, n <= max(1, totalLines) else { return nil }
        return n
    }

    private func commitGoToLine() {
        guard let line = targetGoToLine else { return }
        onGoToLine(line)
        onDismiss()
    }
}
