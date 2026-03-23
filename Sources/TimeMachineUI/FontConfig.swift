import SwiftUI

public struct FontConfig {
    public var name: String
    public var size: CGFloat

    public init(name: String = "Menlo", size: CGFloat = 12) {
        self.name = name
        self.size = size
    }

    public var font: Font {
        .custom(name, size: size)
    }
}
