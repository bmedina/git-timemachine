import SwiftUI
import Foundation

public struct ColorMapping {
    public static func backgroundColor(for date: Date, in range: ClosedRange<Date>) -> Color {
        let totalInterval = range.upperBound.timeIntervalSince(range.lowerBound)
        let lineInterval = date.timeIntervalSince(range.lowerBound)
        let t = totalInterval > 0 ? lineInterval / totalInterval : 0.5

        // Old lines: light/pale green; recent lines: medium green
        // Interpolate so black text always has good contrast
        let r = 0.85 - (0.30 * t)  // 0.85 -> 0.55
        let g = 0.95 - (0.15 * t)  // 0.95 -> 0.80
        let b = 0.85 - (0.30 * t)  // 0.85 -> 0.55

        return Color(red: r, green: g, blue: b)
    }
}
