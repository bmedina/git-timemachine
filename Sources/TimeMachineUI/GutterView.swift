import SwiftUI
import TimeMachineCore

enum GutterAnnotation {
    case none
    case dateAndAuthor(date: Date, author: String)
    case commitHash(String, githubURL: URL?)
}

private struct GutterHashView: View {
    let hash: String
    let githubURL: URL?
    @State private var isHovering = false

    var body: some View {
        Text(verbatim: "#\(hash)")
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .underline(isHovering && githubURL != nil)
            .onHover { hovering in
                guard githubURL != nil else { return }
                isHovering = hovering
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onTapGesture {
                guard let url = githubURL else { return }
                NSWorkspace.shared.open(url)
            }
    }
}

struct GutterView: View {
    let lineNumber: Int
    let annotation: GutterAnnotation
    let font: Font

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(lineNumber)")
                .frame(width: 40, alignment: .trailing)
                .foregroundStyle(.secondary)

            switch annotation {
            case .none:
                Text("").frame(width: 80, alignment: .leading)
                Text("").frame(width: 120, alignment: .leading)

            case .dateAndAuthor(let date, let author):
                Text(Self.dateFormatter.string(from: date))
                    .frame(width: 80, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(author)
                    .frame(width: 120, alignment: .leading)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.secondary)

            case .commitHash(let hash, let githubURL):
                GutterHashView(hash: hash, githubURL: githubURL)
                    .frame(width: 208, alignment: .leading)
            }
        }
        .font(font)
    }
}
