import SwiftUI
import TimeMachineCore

struct CommitSlider: View {
    @Binding var currentIndex: Double
    let maxIndex: Int
    let commitSummary: String
    let commitDate: String
    var selectionLifetime: [ClosedRange<Int>] = []
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Oldest")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ZStack {
                    // Lifetime bands behind the slider — one segment per contiguous run
                    if !selectionLifetime.isEmpty, maxIndex > 0 {
                        GeometryReader { geo in
                            let trackWidth = geo.size.width
                            ForEach(Array(selectionLifetime.enumerated()), id: \.offset) { _, range in
                                let startFrac = CGFloat(range.lowerBound) / CGFloat(maxIndex)
                                let endFrac = CGFloat(range.upperBound) / CGFloat(maxIndex)
                                let barX = trackWidth * startFrac
                                let barWidth = trackWidth * (endFrac - startFrac)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.accentColor.opacity(0.25))
                                    .frame(width: max(barWidth, 4), height: 10)
                                    .offset(x: barX)
                            }
                        }
                        .frame(height: 10)
                    }
                    // Hide tick marks when there are too many commits to render
                    // them legibly. Past this threshold, omit `step:` and snap
                    // manually so the underlying NSSlider draws no tick marks.
                    if maxIndex <= 64 {
                        Slider(value: $currentIndex, in: 0...Double(maxIndex), step: 1)
                            .onChange(of: currentIndex) { _, newValue in
                                onChange(Int(newValue))
                            }
                    } else {
                        Slider(value: $currentIndex, in: 0...Double(maxIndex))
                            .onChange(of: currentIndex) { _, newValue in
                                let snapped = newValue.rounded()
                                if currentIndex != snapped { currentIndex = snapped }
                                onChange(Int(snapped))
                            }
                    }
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
