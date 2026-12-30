import CoreGraphics

/// Places the dictation panel next to the text caret or field. All rectangles use Cocoa
/// screen coordinates (origin at the bottom left, y grows upward).
public enum PanelPlacement {
    public enum Side: Equatable, Sendable { case above, below }

    public static let gap: CGFloat = 8

    /// Picks the side once, using the tallest the panel can become, so the panel does not
    /// jump from one side of the caret to the other while the text grows.
    public static func side(anchor: CGRect, tallest: CGFloat, screen: CGRect) -> Side {
        let above = screen.maxY - anchor.maxY - gap
        let below = anchor.minY - screen.minY - gap
        if above >= tallest { return .above }
        if below >= tallest { return .below }
        return above >= below ? .above : .below
    }

    /// The edge facing the anchor stays put, so the panel grows away from the caret.
    public static func origin(anchor: CGRect, side: Side, size: CGSize, screen: CGRect) -> CGPoint {
        let x = min(max(anchor.minX, screen.minX), max(screen.minX, screen.maxX - size.width))
        let y = side == .above ? anchor.maxY + gap : anchor.minY - gap - size.height
        return CGPoint(x: x, y: min(max(y, screen.minY), max(screen.minY, screen.maxY - size.height)))
    }
}
