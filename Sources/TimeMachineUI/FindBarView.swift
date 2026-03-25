import SwiftUI

// MARK: - FindBarMode

enum FindBarMode {
    case goToLine
}

// MARK: - FindBarView

/// Floating overlay bar for go-to-line (and, in later slices, text search).
/// Anchored to the top-right of the blame content area.
struct FindBarView: View {
    let mode: FindBarMode
    let totalLines: Int
    let onGoToLine: (Int) -> Void
    let onDismiss: () -> Void

    @State private var input: String = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .frame(width: 160)
                .focused($isInputFocused)
                .onSubmit { commit() }
                .onKeyPress(.escape) {
                    onDismiss()
                    return .handled
                }

            Button("Go", action: commit)
                .buttonStyle(.borderless)
                .foregroundStyle(targetLine != nil ? Color.primary : Color.secondary)
                .disabled(targetLine == nil)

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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
        .padding(10)
        .onAppear { isInputFocused = true }
    }

    private var placeholder: String {
        "Go to line (1–\(max(1, totalLines)))"
    }

    private var targetLine: Int? {
        guard let n = Int(input.trimmingCharacters(in: .whitespaces)),
              n >= 1, n <= max(1, totalLines) else { return nil }
        return n
    }

    private func commit() {
        guard let line = targetLine else { return }
        onGoToLine(line)
        onDismiss()
    }
}
