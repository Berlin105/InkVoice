import AppKit
import InkVoiceCore

struct PreviewFeedback {
    enum Microphone {
        case listening, speech, stopped

        var color: NSColor {
            switch self {
            case .listening, .stopped: NSColor(srgbRed: 214/255, green: 191/255, blue: 1, alpha: 1)
            case .speech: NSColor(srgbRed: 128/255, green: 216/255, blue: 1, alpha: 1)
            }
        }
    }

    let microphone: Microphone
    let status: String

    init(live: Bool, inSpeech: Bool, hearingSpeech: Bool, finalizing: Bool,
         hasText: Bool, keysUnavailable: Bool) {
        // The microphone follows live input even while an earlier phrase is finishing.
        microphone = live ? (hearingSpeech ? .speech : .listening) : .stopped
        if !live || (finalizing && !inSpeech) {
            status = "Finalizing…"
        } else {
            status = keysUnavailable ? "Listening • Return/Escape keys unavailable" :
                (inSpeech || hasText ? "Transcribing…" : "Listening…")
        }
    }
}

@MainActor
final class PreviewPanel {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 410, height: 90),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let label = NSTextField(labelWithString: "")
    let microphone = NSImageView()
    private var bright = true
    private var activity = PreviewFeedback.Microphone.listening
    // Compact status while a verified Return is pending.
    let sendingLabel = NSTextField(labelWithString: "Sending…")
    private let tint = NSBox()
    // A static green hairline along the bottom edge while sending, fading out at both ends.
    private let bar = NSView()
    private let box = NSVisualEffectView()
    private static let sendingHeight: CGFloat = 38
    private static let sendingWidth: CGFloat = 190
    let scroll = NSScrollView()
    let content = NSTextView()
    let copyButton = NSButton(image: NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy text")!,
                              target: nil, action: nil)
    let insertButton = NSButton(image: PreviewPanel.insertIcon, target: nil, action: nil)
    let closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close preview")!,
                               target: nil, action: nil)

    // Two lines of text and a down arrow: a lighter take on the "text.insert" symbol.
    private static let insertIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let path = NSBezierPath()
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: 2, y: 13)); path.line(to: NSPoint(x: 14, y: 13))
            path.move(to: NSPoint(x: 2, y: 9)); path.line(to: NSPoint(x: 8, y: 9))
            path.move(to: NSPoint(x: 12, y: 10)); path.line(to: NSPoint(x: 12, y: 2.5))
            path.move(to: NSPoint(x: 9, y: 5.5)); path.line(to: NSPoint(x: 12, y: 2.5)); path.line(to: NSPoint(x: 15, y: 5.5))
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Insert now"
        return image
    }()

    init() {
        panel.level = .floating
        // Keep the buttons working while an alert (such as Add to Personal Dictionary) is open.
        panel.worksWhenModal = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated {
                guard let self else { return }
                if !self.placing { self.dragged = true }
                self.remember()
            }
        }
        panel.appearance = NSAppearance(named: .darkAqua)
        box.material = .popover
        box.state = .active
        box.maskImage = Self.normalMask
        // A tint on the effect view's own layer is hidden behind the material.
        tint.frame = box.bounds
        tint.boxType = .custom
        tint.borderWidth = 0
        tint.borderColor = .clear
        tint.cornerRadius = 16
        applyColors(sending: false)
        tint.autoresizingMask = [.width, .height]
        box.addSubview(tint)
        panel.contentView = box
        label.font = Self.rounded(12, .semibold)
        content.font = Self.bodyFont
        content.textColor = Self.bodyColor
        content.drawsBackground = false
        content.isEditable = false
        content.isSelectable = false
        content.textContainerInset = .zero
        content.isVerticallyResizable = true
        content.textContainer?.widthTracksTextView = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        // Overlay style: no permanent track, even when macOS is set to always show scroll bars.
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = content
        microphone.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Microphone")
        microphone.setAccessibilityLabel("Listening")
        microphone.contentTintColor = activity.color
        box.addSubview(microphone)
        box.addSubview(label)
        box.addSubview(scroll)
        sendingLabel.font = Self.rounded(16, .semibold)
        sendingLabel.alignment = .center
        sendingLabel.textColor = NSColor(srgbRed: 0.69, green: 0.81, blue: 0.745, alpha: 1)
        sendingLabel.isHidden = true
        box.addSubview(sendingLabel)
        let gradient = CAGradientLayer()
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.colors = [CGColor(srgbRed: 0.33, green: 0.59, blue: 0.455, alpha: 0),
                           CGColor(srgbRed: 0.33, green: 0.59, blue: 0.455, alpha: 1),
                           CGColor(srgbRed: 0.33, green: 0.59, blue: 0.455, alpha: 0)]
        gradient.locations = [0, 0.5, 1]
        bar.wantsLayer = true
        bar.layer = gradient
        bar.frame = NSRect(x: 0, y: 0, width: Self.sendingWidth, height: 2)
        bar.autoresizingMask = [.width]
        bar.isHidden = true
        box.addSubview(bar)
        for button in [insertButton, copyButton, closeButton] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = Self.bodyColor
            box.addSubview(button)
        }
        insertButton.setAccessibilityLabel("Insert now. Double-click to insert and close.")
        insertButton.toolTip = "Insert now. Double-click to insert and close."
        copyButton.setAccessibilityLabel("Copy text")
        closeButton.setAccessibilityLabel("Close preview")
    }

    // A mask image clips the material and the window shadow to the rounded shape;
    // layer corner rounding leaves the window's square corners visible.
    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
    private static let normalMask = mask(radius: 16)
    private static let sendingMask = mask(radius: 12)

    // Rounded 15 pt type with open line and letter spacing and a softened white; the heavier
    // look of light text on the translucent purple made the old 16 pt text feel dense.
    private static let bodyFont = rounded(15, .regular)
    static let typedColor = NSColor(srgbRed: 136/255, green: 243/255, blue: 237/255, alpha: 1)
    private static let bodyColor = NSColor(white: 0.97, alpha: 1)
    private static let bodyAttributes: [NSAttributedString.Key: Any] = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4.5
        return [.font: bodyFont, .paragraphStyle: style, .kern: 0.15]
    }()

    // The rounded system font, or the plain one if it isn't available.
    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let design = base.fontDescriptor.withDesign(.rounded),
              let font = NSFont(descriptor: design, size: size) else { return base }
        return font
    }

    private func applyColors(sending: Bool) {
        tint.fillColor = sending
            ? NSColor(srgbRed: 0.09, green: 0.114, blue: 0.106, alpha: 0.98)
            : NSColor(white: 0.34, alpha: 0.82)
    }

    func setListeningBrightness(_ bright: Bool) {
        self.bright = bright
        guard activity == .listening, !microphone.isHidden, panel.isVisible else { return }
        microphone.alphaValue = bright ? 1 : 0.65
    }

    func setActivity(_ next: PreviewFeedback.Microphone) {
        guard next != activity else { return }
        activity = next
        microphone.contentTintColor = next.color
        microphone.alphaValue = next == .listening && !bright ? 0.65 : 1
        microphone.setAccessibilityLabel(next == .speech ? "Speech detected" :
            (next == .stopped ? "Microphone off" : "Listening"))
    }

    func show(_ status: String, _ text: String = "", error: Bool = false, canInsert: Bool = false,
              sending: Bool = false, typed: [NSRange] = [], activity: PreviewFeedback.Microphone = .listening) {
        layout(status, text, error: error, canInsert: canInsert, sending: sending, typed: typed, activity: activity)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func layout(_ status: String, _ text: String = "", error: Bool = false, canInsert: Bool = false,
                sending: Bool = false, typed: [NSRange] = [], activity: PreviewFeedback.Microphone = .listening) {
        // While sending, the panel is compact whatever the text length; the top edge stays put.
        let height = sending ? 0 : min(220, max(32, ceil((text as NSString).boundingRect(
            with: NSSize(width: 350, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: Self.bodyAttributes).height) + 10))
        let size = NSSize(width: sending ? Self.sendingWidth : 410, height: sending ? Self.sendingHeight : height + 46)
        if !panel.isVisible { anchorToCaret() }
        var origin = panel.isVisible ? panel.frame.origin : startingOrigin(size)
        if let anchor, !dragged {
            origin = PanelPlacement.origin(anchor: anchor.rect, side: anchor.side, size: size, screen: anchor.screen)
        } else if panel.isVisible && (sending || panel.frame.width == Self.sendingWidth) {
            // Sending shrinks the panel around its horizontal centre; the top edge stays put.
            origin.x = panel.frame.midX - size.width / 2
            origin.y = panel.frame.maxY - size.height
        }
        if let area = panel.screen?.visibleFrame, panel.isVisible {
            origin.x = max(area.minX, min(origin.x, area.maxX - size.width))
            origin.y = max(area.minY, min(origin.y, area.maxY - size.height))
        }
        placing = true
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        placing = false

        applyColors(sending: sending)
        box.maskImage = sending ? Self.sendingMask : Self.normalMask
        tint.cornerRadius = sending ? 12 : 16
        scroll.isHidden = sending
        sendingLabel.isHidden = !sending
        bar.isHidden = !sending
        for button in [insertButton, copyButton, closeButton] { button.isHidden = sending }
        sendingLabel.frame = NSRect(x: 13, y: (size.height - 22) / 2 + 1, width: size.width - 26, height: 22)
        bar.frame = NSRect(x: 0, y: 0, width: size.width, height: 2)
        let showMic = !sending && microphone.image != nil
        microphone.isHidden = !showMic
        label.isHidden = sending || (showMic && status == "Listening…" && !error)
        if showMic {
            setActivity(activity)
            microphone.frame = NSRect(x: 16, y: height + 16, width: 18, height: 18)
            microphone.alphaValue = activity == .listening && !bright ? 0.65 : 1
        }
        insertButton.isEnabled = canInsert && !sending
        copyButton.isEnabled = !text.isEmpty && !sending
        closeButton.isEnabled = !sending
        if sending {
            content.string = ""
            return
        }
        insertButton.frame = NSRect(x: 308, y: height + 11, width: 28, height: 28)
        copyButton.frame = NSRect(x: 340, y: height + 11, width: 28, height: 28)
        closeButton.frame = NSRect(x: 372, y: height + 11, width: 28, height: 28)
        let labelX = showMic ? microphone.frame.maxX + 6 : 16
        label.frame = NSRect(x: labelX, y: height + 16, width: insertButton.frame.minX - 4 - labelX, height: 18)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = error ? .systemOrange : Self.bodyColor
        label.stringValue = status
        label.toolTip = status
        scroll.frame = NSRect(x: 13, y: 10, width: size.width - 26, height: height)
        content.frame.size = scroll.contentSize
        var attributes = Self.bodyAttributes
        attributes[.foregroundColor] = Self.bodyColor
        content.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        for range in typed {
            content.textStorage?.addAttribute(.foregroundColor, value: Self.typedColor, range: range)
        }
        scrollToEnd()
    }

    /// Lays the text out first, then shows its last lines. Scrolling before the layout
    /// is finished used to land on stale heights and hide the newest words.
    private func scrollToEnd() {
        let visible = scroll.contentSize
        var used = visible.height
        if let layout = content.textLayoutManager {
            layout.ensureLayout(for: layout.documentRange)
            used = ceil(layout.usageBoundsForTextContainer.height)
        } else if let layout = content.layoutManager, let container = content.textContainer {
            layout.ensureLayout(for: container)
            used = ceil(layout.usedRect(for: container).height)
        }
        content.frame = NSRect(x: 0, y: 0, width: visible.width, height: max(used, visible.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: content.frame.height - visible.height))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    // The place the user dragged the panel to, as an offset from the corner of
    // whichever screen it is on, so it follows the active display.
    private static let offsetKey = "PanelOffset"
    private var placing = false

    static let followKey = "PanelFollowsCursor"
    // Where the text caret or field was when the panel appeared. The panel keeps its side of it
    // until it is hidden, unless the user drags it somewhere else.
    private var anchor: (rect: CGRect, side: PanelPlacement.Side, screen: CGRect)?
    private var dragged = false
    private static let tallest: CGFloat = 220 + 46

    private func anchorToCaret() {
        anchor = nil
        dragged = false
        guard UserDefaults.standard.bool(forKey: Self.followKey), let rect = CaretLocator.locate() else { return }
        let point = CGPoint(x: rect.minX, y: rect.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        let area = screen.visibleFrame
        anchor = (rect, PanelPlacement.side(anchor: rect, tallest: Self.tallest, screen: area), area)
    }

    private func remember() {
        guard !placing, sendingLabel.isHidden, panel.isVisible, let area = panel.screen?.visibleFrame else { return }
        UserDefaults.standard.set([panel.frame.minX - area.minX, panel.frame.minY - area.minY],
                                  forKey: Self.offsetKey)
    }

    private func startingOrigin(_ size: NSSize) -> NSPoint {
        guard let area = Self.activeScreen()?.visibleFrame else { return .zero }
        var offset = CGPoint(x: (area.width - size.width) / 2, y: 45)
        if let saved = UserDefaults.standard.array(forKey: Self.offsetKey) as? [Double], saved.count == 2 {
            offset = CGPoint(x: saved[0], y: saved[1])
        }
        return NSPoint(x: min(max(area.minX + offset.x, area.minX), area.maxX - size.width),
                       y: min(max(area.minY + offset.y, area.minY), area.maxY - size.height))
    }

    /// The screen of the front app's top window. Falls back to the pointer's screen.
    private static func activeScreen() -> NSScreen? {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]],
           let top = windows.first(where: {
               $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0
                   && (($0[kCGWindowBounds as String] as? NSDictionary).flatMap(CGRect.init(dictionaryRepresentation:))
                       .map { $0.width > 100 && $0.height > 100 } ?? false)
           }),
           let bounds = (top[kCGWindowBounds as String] as? NSDictionary).flatMap(CGRect.init(dictionaryRepresentation:)),
           let primary = NSScreen.screens.first {
            // Quartz puts the origin at the top left of the primary display.
            let center = CGPoint(x: bounds.midX, y: primary.frame.height - bounds.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return screen }
        }
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? NSScreen.screens.first
    }
}
