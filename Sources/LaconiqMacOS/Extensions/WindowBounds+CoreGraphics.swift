#if os(macOS)
#if canImport(CoreGraphics)
import CoreGraphics
import LaconiqCore

extension WindowBounds {
    public init(rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}
#endif
#endif
