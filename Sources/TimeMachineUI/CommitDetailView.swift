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

    private static let bodyDisplayLimit = 2000

    private var displayBody: String {
        guard commit.body.count > Self.bodyDisplayLimit else { return commit.body }
        let truncated = String(commit.body.prefix(Self.bodyDisplayLimit))
        // Trim to the last newline so we don't cut mid-line
        let cutPoint = truncated.lastIndex(of: "\n") ?? truncated.endIndex
        return String(truncated[..<cutPoint])
    }

    private var isTruncated: Bool {
        commit.body.count > Self.bodyDisplayLimit
    }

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
                    Text(displayBody)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    if isTruncated {
                        Text("… \(commit.body.count - displayBody.count) more characters")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
