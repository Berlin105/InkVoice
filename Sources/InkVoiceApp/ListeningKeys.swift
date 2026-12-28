import AppKit
import ApplicationServices

/// Only intercept unmodified Return during an opted-in recording.
enum ListeningAction: Equatable {
    case escape, enter

    static let apps: Set<String> = ["com.openai.chat", "com.openai.codex",
                                    "com.anthropic.claudefordesktop", "com.google.GeminiMacOS",
                                    "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
                                    "com.google.Chrome.app.gdfaincndogidkdcdkhapmbffkckdkhn"]

    static func resolve(code: Int64, flags: CGEventFlags, enabled: Bool, app: String?,
                        geminiEditor: () -> Bool = { false }) -> Self? {
        guard flags.intersection([.maskShift, .maskCommand, .maskControl, .maskAlternate]).isEmpty
        else { return nil }
        if code == 53 { return .escape }
        guard enabled, code == 36 || code == 76, let app,
              apps.contains(app) || (app == "com.google.Chrome" && geminiEditor()) else { return nil }
        return .enter
    }
}

/// Track only keys consumed by this session. A held key must never trigger
/// another action, even if a modifier or the front application changes.
struct KeyPresses {
    private var held = Set<Int64>()
    var awaitingRelease: Bool { !held.isEmpty }
    var stillPressed: Bool {
        held.contains { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
    }

    enum Result: Equatable { case pass, swallow, perform(ListeningAction) }

    mutating func process(code: Int64, down: Bool, repeated: Bool, action: ListeningAction?) -> Result {
        if !down { return held.remove(code) == nil ? .pass : .swallow }
        if held.contains(code) { return .swallow }
        guard !repeated, let action else { return .pass }
        held.insert(code)
        return .perform(action)
    }
}

@MainActor
final class ListeningKeys {
    var onAction: ((ListeningAction, pid_t?, AXUIElement?) -> Void)?
    var onDisabled: (() -> Void)?
    var interceptsReturn = false
    var awaitingRelease: Bool { presses.awaitingRelease }
    var stillPressed: Bool { presses.stillPressed }
    var running: Bool { tap != nil }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var presses = KeyPresses()

    /// Returns false when the key tap could not be created.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<ListeningKeys>.fromOpaque(refcon).takeUnretainedValue()
            let swallow = MainActor.assumeIsolated { owner.handle(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        let loopSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
        tap = port
        source = loopSource
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        presses = KeyPresses()
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
                if CGEvent.tapIsEnabled(tap: tap) { return false }
            }
            presses = KeyPresses()
            onDisabled?()
            return false
        }
        guard event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) else { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard code == 36 || code == 76 || code == 53 else { return false }
        guard type == .keyDown || type == .keyUp else { return false }
        let app = NSWorkspace.shared.frontmostApplication
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        var chromeField: AXUIElement?
        let action = ListeningAction.resolve(code: code, flags: event.flags,
                                             enabled: interceptsReturn, app: app?.bundleIdentifier) {
            guard type == .keyDown, !repeated, let app else { return false }
            chromeField = Destination.geminiEditor(pid: app.processIdentifier)
            return chromeField != nil
        }
        switch presses.process(code: code, down: type == .keyDown, repeated: repeated, action: action) {
        case .pass: return false
        case .swallow: return true
        case .perform(let key):
            onAction?(key, app?.processIdentifier, chromeField)
            return true
        }
    }
}
