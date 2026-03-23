import SwiftUI
import TimeMachineCore

struct CommitSlider: View {
    @Binding var currentIndex: Double
    let maxIndex: Int
    let commitSummary: String
    let commitDate: String
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Oldest")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(
                    value: $currentIndex,
                    in: 0...Double(max(1, maxIndex)),
                    step: 1
                )
                .onChange(of: currentIndex) { _, newValue in
                    onChange(Int(newValue))
                }
                Text("Newest")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("\(Int(currentIndex) + 1) / \(maxIndex + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(commitDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(commitSummary)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
