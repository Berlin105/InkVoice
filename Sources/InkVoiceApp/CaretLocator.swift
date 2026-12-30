import AppKit
import ApplicationServices

/// Finds where the user is typing, as a rectangle in Cocoa screen coordinates.
/// Tries the caret first, then the focused field; returns nil when the app reports neither,
/// so the panel keeps its usual place. Every call is short-timeout and the whole lookup is capped.
enum CaretLocator {
    private static let callTimeout: Float = 0.02
    private static let budget: TimeInterval = 0.08
    // A text field taller than this is a document, whose caret we could not see; not worth anchoring to.
    private static let tallestField: CGFloat = 220

    @MainActor
    static func locate() -> CGRect? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else { return nil }
        let started = Date()
        let application = AXUIElementCreateApplication(app.processIdentifier)
        guard AXUIElementSetMessagingTimeout(application, callTimeout) == .success,
              let value = read(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let field = value as! AXUIElement
        _ = AXUIElementSetMessagingTimeout(field, callTimeout)
        func inTime() -> Bool { Date().timeIntervalSince(started) < budget }

        if let caret = caretRect(in: field, inTime: inTime), let rect = screenRect(caret) { return rect }
        guard inTime(), let frame = frame(of: field), let rect = screenRect(frame),
              rect.height <= tallestField else { return nil }
        return rect
    }

    private static func caretRect(in field: AXUIElement, inTime: () -> Bool) -> CGRect? {
        guard let selection = read(field, kAXSelectedTextRangeAttribute),
              CFGetTypeID(selection) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        let end = range.location + range.length
        // Apps differ: some answer for an empty range, others only for a character next to the caret.
        let tries: [(location: Int, length: Int, trailing: Bool)] = [(end, 0, false), (end - 1, 1, true), (end, 1, false)]
        for attempt in tries where attempt.location >= 0 && inTime() {
            guard var rect = bounds(of: field, location: attempt.location, length: attempt.length),
                  rect.height > 0, rect.height < 120, rect.origin != .zero else { continue }
            if attempt.length == 1 { rect = CGRect(x: attempt.trailing ? rect.maxX : rect.minX, y: rect.minY, width: 1, height: rect.height) }
            return rect
        }
        return nil
    }

    private static func bounds(of field: AXUIElement, location: Int, length: Int) -> CGRect? {
        var range = CFRange(location: location, length: length)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         parameter, &result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(result as! AXValue, .cgRect, &rect), rect.origin.x.isFinite, rect.origin.y.isFinite
        else { return nil }
        return rect
    }

    private static func frame(of field: AXUIElement) -> CGRect? {
        guard let position = read(field, kAXPositionAttribute), let size = read(field, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent), extent.width > 0, extent.height > 0 else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// Accessibility uses a top-left origin on the primary display; AppKit uses bottom-left.
    /// Rejects rectangles that are not on any screen, which apps return for unsupported queries.
    private static func screenRect(_ quartz: CGRect) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        let rect = CGRect(x: quartz.minX, y: primary.frame.height - quartz.maxY, width: quartz.width, height: quartz.height)
        let probe = CGPoint(x: rect.minX + 0.5, y: rect.midY)
        guard NSScreen.screens.contains(where: { $0.frame.contains(probe) }) else { return nil }
        return rect
    }

    private static func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}
