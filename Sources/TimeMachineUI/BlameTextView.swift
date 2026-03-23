import SwiftUI
import TimeMachineCore

struct BlameLineRow: View {
    let line: BlameLine
    let dateRange: ClosedRange<Date>
    let font: Font

    var body: some View {
        HStack(spacing: 0) {
            GutterView(
                lineNumber: line.id,
                date: line.authorDate,
                author: line.author,
                font: font
            )
            .fixedSize()

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 4)

            Text(line.content)
                .font(font)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(ColorMapping.backgroundColor(for: line.authorDate, in: dateRange))
    }
}

struct BlameTextView: View {
    let blame: BlameResult
    let font: Font

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(blame.lines) { line in
                    BlameLineRow(line: line, dateRange: blame.dateRange, font: font)
                }
            }
        }
    }
}
