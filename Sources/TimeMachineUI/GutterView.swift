import SwiftUI
import TimeMachineCore

struct GutterView: View {
    let lineNumber: Int
    let isGroupStart: Bool
    let date: Date
    let author: String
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

            if isGroupStart {
                Text(Self.dateFormatter.string(from: date))
                    .frame(width: 80, alignment: .leading)
                    .foregroundStyle(.secondary)

                Text(author)
                    .frame(width: 120, alignment: .leading)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.secondary)
            } else {
                Text("")
                    .frame(width: 80, alignment: .leading)
                Text("")
                    .frame(width: 120, alignment: .leading)
            }
        }
        .font(font)
    }
}
