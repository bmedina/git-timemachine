import AppKit
import SwiftUI
import TimeMachineCore

struct CommitDetailView: View {
    let commit: Commit
    var githubRepoURL: URL?
    @Binding var isExpanded: Bool
    @Binding var panelHeight: CGFloat

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let bodyDisplayLimit = 2000
    private static let expandedMinHeight: CGFloat = 150

    private var displayBody: String {
        guard commit.body.count > Self.bodyDisplayLimit else { return commit.body }
        let truncated = String(commit.body.prefix(Self.bodyDisplayLimit))
        let cutPoint = truncated.lastIndex(of: "\n") ?? truncated.endIndex
        return String(truncated[..<cutPoint])
    }

    private var isTruncated: Bool {
        commit.body.count > Self.bodyDisplayLimit
    }

    private var githubCommitURL: URL? {
        guard let base = githubRepoURL else { return nil }
        return GitHubURL.commitURL(repoWebURL: base, sha: commit.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Collapsed header — always visible
            Button(action: toggleExpanded) {
                HStack(spacing: 8) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(width: 10)

                    Text(commit.summary)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer()

                    hashLabel
                        .font(.caption)

                    Label(commit.author, systemImage: "person")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Label(Self.dateFormatter.string(from: commit.authorDate), systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Expanded body
            if isExpanded {
                Divider()
                    .padding(.horizontal, 10)

                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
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
                        } else {
                            Text("No additional details")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func toggleExpanded() {
        isExpanded.toggle()
        if isExpanded {
            panelHeight = max(panelHeight, Self.expandedMinHeight)
        }
    }

    @ViewBuilder
    private var hashLabel: some View {
        if let url = githubCommitURL {
            GitHubHashLink(shortHash: commit.shortHash, url: url)
        } else {
            Label(commit.shortHash, systemImage: "number")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

private struct GitHubHashLink: View {
    let shortHash: String
    let url: URL
    @State private var isHovering = false

    var body: some View {
        Label(shortHash, systemImage: "number")
            .font(.system(.body, design: .monospaced))
            .underline(isHovering)
            .opacity(isHovering ? 1.0 : 0.7)
            .onHover { hovering in
                isHovering = hovering
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onTapGesture { NSWorkspace.shared.open(url) }
    }
}
