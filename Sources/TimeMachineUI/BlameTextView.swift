import SwiftUI
import TimeMachineCore

struct BlameLineRow: View {
    let line: BlameLine
    let isGroupStart: Bool
    let dateRange: ClosedRange<Date>
    let font: Font
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            GutterView(
                lineNumber: line.id,
                isGroupStart: isGroupStart,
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
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(
            isSelected
                ? Color.accentColor.opacity(0.25)
                : ColorMapping.backgroundColor(for: line.authorDate, in: dateRange)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// A flattened row for the blame view — either a group separator or a blame line.
private struct BlameRow: Identifiable {
    enum Kind {
        case separator
        case line(BlameLine, isGroupStart: Bool, groupId: Int)
    }
    let id: Int  // negative for separators, positive (line.id) for lines
    let kind: Kind

    static func flatten(_ groups: [BlameGroup]) -> [BlameRow] {
        var rows: [BlameRow] = []
        for group in groups {
            if group.id > 0 {
                rows.append(BlameRow(id: -(group.id), kind: .separator))
            }
            for (index, line) in group.lines.enumerated() {
                rows.append(BlameRow(
                    id: line.id,
                    kind: .line(line, isGroupStart: index == 0, groupId: group.id)
                ))
            }
        }
        return rows
    }
}

struct BlameTextView: View {
    let blame: BlameResult
    let font: Font
    let selectedGroupId: Int?
    let scrollToLine: Int?
    let onLineTap: (BlameLine) -> Void
    let onScrollComplete: () -> Void

    var body: some View {
        let rows = BlameRow.flatten(blame.groups)
        let dateRange = blame.dateRange
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        switch row.kind {
                        case .separator:
                            Rectangle()
                                .fill(Color(nsColor: .separatorColor))
                                .frame(height: 1)
                        case let .line(line, isGroupStart, groupId):
                            BlameLineRow(
                                line: line,
                                isGroupStart: isGroupStart,
                                dateRange: dateRange,
                                font: font,
                                isSelected: groupId == selectedGroupId,
                                onTap: { onLineTap(line) }
                            )
                            .id(line.id)
                        }
                    }
                }
            }
            .onAppear {
                if let lineId = scrollToLine {
                    proxy.scrollTo(lineId, anchor: .center)
                    onScrollComplete()
                }
            }
            .onChange(of: scrollToLine) { _, newValue in
                if let lineId = newValue {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(lineId, anchor: .center)
                    }
                    onScrollComplete()
                }
            }
        }
    }
}
