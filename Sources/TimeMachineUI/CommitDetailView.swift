import SwiftUI
import TimeMachineCore

struct CommitDetailView: View {
    let commit: Commit

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Label(commit.shortHash, systemImage: "number")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Label(commit.author, systemImage: "person")
                        .foregroundStyle(.secondary)

                    Label(Self.dateFormatter.string(from: commit.authorDate), systemImage: "calendar")
                        .foregroundStyle(.secondary)

                    Spacer()
                }

                Text(commit.summary)
                    .font(.headline)

                if !commit.body.isEmpty {
                    Text(commit.body)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
