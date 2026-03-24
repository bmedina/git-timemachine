import SwiftUI
import Foundation

public struct ColorMapping {
    public static func backgroundColor(for date: Date, in range: ClosedRange<Date>, colorScheme: ColorScheme) -> Color {
        let totalInterval = range.upperBound.timeIntervalSince(range.lowerBound)
        let lineInterval = date.timeIntervalSince(range.lowerBound)
        let t = totalInterval > 0 ? lineInterval / totalInterval : 0.5

        if colorScheme == .dark {
            // Dark mode: keep greens dark enough for white text to be readable
            // Old lines: very dark green; recent lines: muted medium green
            let r = 0.08 + (0.07 * t)  // 0.08 -> 0.15
            let g = 0.18 + (0.20 * t)  // 0.18 -> 0.38
            let b = 0.08 + (0.07 * t)  // 0.08 -> 0.15
            return Color(red: r, green: g, blue: b)
        } else {
            // Light mode: pale to medium green, black text always readable
            let r = 0.85 - (0.30 * t)  // 0.85 -> 0.55
            let g = 0.95 - (0.15 * t)  // 0.95 -> 0.80
            let b = 0.85 - (0.30 * t)  // 0.85 -> 0.55
            return Color(red: r, green: g, blue: b)
        }
    }
}
