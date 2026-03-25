import SwiftUI
import TimeMachineCore

struct CommitSlider: View {
    @Binding var currentIndex: Double
    let maxIndex: Int
    var selectionLifetime: [ClosedRange<Int>] = []
    let onChange: (Int) -> Void

    @State private var sliderWidth: CGFloat = 0

    // Show tick marks when there is at least 3px per tick slot (1px tick + 2px gap).
    private var showTicks: Bool {
        guard maxIndex > 0, sliderWidth > 0 else { return true }
        return sliderWidth / CGFloat(maxIndex) >= 3.0
    }

    var body: some View {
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
                    if showTicks {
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
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { sliderWidth = geo.size.width }
                            .onChange(of: geo.size.width) { _, w in sliderWidth = w }
                    }
                )
                Text("Newest")
                    .font(.caption)
                    .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
