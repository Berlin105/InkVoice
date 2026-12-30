import AppKit
import ApplicationServices
import Carbon.HIToolbox
import InkVoiceCore

/// An editable caret or selection in the focused control just before delivery.
/// If a target cannot be validated, leave the text in the recovery panel.
struct Destination {
    let element: AXUIElement
    let pid: pid_t
    var state: FieldState
    enum Mode { case direct, paste, webPaste }
    let mode: Mode
    var hasReportedRange = true

    struct Field: Equatable {
        let pid: pid_t
        let element: AXUIElement

        // Recheck the original non-secure control with bounded AX calls in the key tap.
        func acceptsTyping() -> Bool {
            let app = AXUIElementCreateApplication(pid)
            guard AXUIElementSetMessagingTimeout(app, 0.025) == .success,
                  let focused = Destination.attribute(app, kAXFocusedUIElementAttribute),
                  CFEqual(focused, element) else { return false }
            let current = focused as! AXUIElement
            guard AXUIElementSetMessagingTimeout(current, 0.025) == .success else { return false }
            var subrole: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &subrole)
            return result == .attributeUnsupported || result == .noValue ||
                (result == .success && subrole as? String != kAXSecureTextFieldSubrole)
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.pid == rhs.pid && CFEqual(lhs.element, rhs.element)
        }
    }

    var field: Field { Field(pid: pid, element: element) }

    private static let chatApps = ["com.openai.codex", "com.openai.chat"]

    private static let webApps = ["com.google.Chrome", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
                                  "com.tinyspeck.slackmacgap", "com.microsoft.edgemac",
                                  "com.anthropic.claudefordesktop"]

    private static func isWeb(_ identifier: String) -> Bool {
        webApps.contains(identifier) || identifier.hasPrefix("com.google.Chrome.app.")
    }

    static func confirmsGeminiPhrase(_ phrase: String, before: String?, after: String?) -> Bool {
        guard let after else { return false }
        return FieldText.occurrences(of: phrase, in: after) > FieldText.occurrences(of: phrase, in: before ?? "")
    }

    static func isGeminiPage(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host?.lowercased() == "gemini.google.com"
            && (url.port == nil || url.port == 443)
    }

    /// Bound synchronous work in the keyboard tap. Only inspect the nearest
    /// web document of the focused editor, never window titles or other tabs.
    static func geminiEditor(pid: pid_t) -> AXUIElement? {
        let deadline = ContinuousClock.now + .milliseconds(65)
        func read(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
            guard ContinuousClock.now < deadline,
                  AXUIElementSetMessagingTimeout(node, 0.015) == .success else { return nil }
            return attribute(node, name)
        }
        func element(_ value: CFTypeRef?) -> AXUIElement? {
            guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        let app = AXUIElementCreateApplication(pid)
        guard let field = element(read(app, kAXFocusedUIElementAttribute)),
              let role = read(field, kAXRoleAttribute) as? String,
              acceptsField(role: role, editable: read(field, "AXEditable") as? Bool, web: true,
                           secure: read(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole,
                           enabled: read(field, kAXEnabledAttribute) as? Bool != false) else { return nil }
        var node = field
        for _ in 0..<48 {
            guard let parent = element(read(node, kAXParentAttribute)),
                  let role = read(parent, kAXRoleAttribute) as? String else { return nil }
            if role == "AXWebArea" {
                let value = read(parent, kAXURLAttribute)
                let url = value as? URL ?? (value as? String).flatMap { URL(string: $0) }
                return isGeminiPage(url) ? field : nil
            }
            node = parent
        }
        return nil
    }

    /// The page builds its accessibility tree some time after it is asked.
    @MainActor private static var exposedAt = [pid_t: Date]()

    private static func currentFocus(of app: NSRunningApplication) -> AXUIElement? {
        let application = AXUIElementCreateApplication(app.processIdentifier)
        guard let focus = attribute(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        return (focus as! AXUIElement)
    }

    /// Re-checks run on the main thread, so the wait here stays short.
    @MainActor private static func focusedElement(of app: NSRunningApplication) -> AXUIElement? {
        var waited = 0
        while true {
            if let focus = currentFocus(of: app) { return focus }
            guard let asked = exposedAt[app.processIdentifier], Date().timeIntervalSince(asked) < 5, waited < 5
            else { return nil }
            Thread.sleep(forTimeInterval: 0.05)
            waited += 1
        }
    }

    /// The focused field of the front app, if any. Used to check that Enter Sends still targets it.
    @MainActor
    static func frontFocusedElement() -> AXUIElement? {
        NSWorkspace.shared.frontmostApplication.flatMap { currentFocus(of: $0) }
    }

    /// Ask Electron and Chromium to expose their editors. Pages stay unexposed until asked.
    /// Waits without blocking the main thread while the page builds its tree.
    @MainActor
    static func prepareEditor() async {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let identifier = app.bundleIdentifier else { return }
        exposeEditors(of: app, identifier: identifier)
        for _ in 0..<20 {
            guard let asked = exposedAt[app.processIdentifier], Date().timeIntervalSince(asked) < 5,
                  currentFocus(of: app) == nil else { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @MainActor
    private static func exposeEditors(of app: NSRunningApplication, identifier: String) {
        guard chatApps.contains(identifier) || isWeb(identifier), hasAccess(to: identifier) else { return }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        // Electron uses AXManualAccessibility; Chromium browsers use AXEnhancedUserInterface.
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"]
        where attribute(application, name) as? Bool != true {
            AXUIElementSetAttributeValue(application, name as CFString, kCFBooleanTrue)
            exposedAt[app.processIdentifier] = Date()
        }
    }

    private static func selection(_ field: AXUIElement) -> CFRange? {
        var range = CFRange()
        guard let value = attribute(field, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cfRange, &range),
              range.location >= 0 else { return nil }
        return range
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success
        else { return nil }
        return value
    }

    static func acceptsField(role: String, editable: Bool?, web: Bool, secure: Bool, enabled: Bool) -> Bool {
        guard !secure, enabled, editable != false else { return false }
        return [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role) || (web && editable == true)
    }

    static func webState(selection: CFRange?, count: Int?) -> FieldState {
        guard let selection, selection.location >= 0, selection.length >= 0,
              selection.location <= Int32.max, selection.length <= Int(Int32.max) - selection.location
        else { return FieldState(caret: 0, length: count) }
        return FieldState(caret: selection.location, length: count, reportedSelectionLength: selection.length)
    }

    static func verifiedState(selection: CFRange?, count: Int?, chat: Bool, selectedText: String = "") -> FieldState? {
        // Only the known chat composers can omit their range when empty.
        let empty = chat && count == 0 ? CFRange(location: 0, length: 0) : nil
        guard let range = selection ?? empty, range.location >= 0,
              range.length == selectedText.utf16.count else { return nil }
        let limit = count ?? Int(Int32.max)
        guard limit <= Int32.max, range.location <= limit, range.length <= limit - range.location else { return nil }
        return FieldState(caret: range.location, length: count, selectedText: selectedText)
    }

    enum Delivery {
        case insert(String, Destination)
        case hold, recover
    }

    /// The onset field is only a fallback for recovery. Resolve each finished
    /// phrase independently, including speech queued during a previous paste.
    static func delivery(_ text: String, onset: Field?, focused: Destination?,
                         session: inout SessionMachine<Field>) -> Delivery {
        switch session.route(onset: onset, focused: focused?.field) {
        case .insert:
            guard let focused else { return .recover }
            let held = session.takeHeld(focused: focused.field, working: false, withFinalPhrase: true)
            return .insert(held.map { $0 + " " + text } ?? text, focused)
        case .hold:
            session.hold(text)
            return .hold
        case .recover:
            return .recover
        }
    }

    mutating func follow(_ text: String, insertedAt origin: Destination) {
        guard field == origin.field, mode == origin.mode else { return }
        state = state.following(text, insertedAt: origin.state)
    }

    @MainActor
    static func focused(failure: inout String?) -> Destination? {
        failure = Diagnostic.noField.rawValue
        guard let app = NSWorkspace.shared.frontmostApplication,
              let identifier = app.bundleIdentifier else { return nil }
        guard hasAccess(to: identifier) else {
            failure = Diagnostic.access.rawValue
            return nil
        }
        exposeEditors(of: app, identifier: identifier)
        guard let field = focusedElement(of: app) else { return nil }
        let web = isWeb(identifier)
        let editable = attribute(field, "AXEditable") as? Bool
        var writable = DarwinBoolean(false)
        guard let role = attribute(field, kAXRoleAttribute) as? String,
              acceptsField(role: role, editable: editable, web: web,
                           secure: IsSecureEventInputEnabled() ||
                               attribute(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole,
                           enabled: attribute(field, kAXEnabledAttribute) as? Bool != false) else { return nil }
        let count = attribute(field, kAXNumberOfCharactersAttribute) as? Int
        let range = selection(field)
        if web {
            failure = nil
            return Destination(element: field, pid: app.processIdentifier,
                               state: Self.webState(selection: range, count: count), mode: .webPaste, hasReportedRange: range != nil)
        }
        failure = Diagnostic.cursor.rawValue
        var selected = ""
        if let range, range.length > 0 {
            failure = Diagnostic.selection.rawValue
            guard range.length <= Int(Int32.max) - range.location else { return nil }
            let reported = attribute(field, kAXSelectedTextAttribute) as? String
            if let reported, reported.utf16.count == range.length {
                selected = reported
            } else {
                guard let value = characters(in: field, at: range.location, count: range.length) else { return nil }
                selected = value
            }
        }
        guard let state = verifiedState(selection: range, count: count, chat: chatApps.contains(identifier),
                                        selectedText: selected)
        else { return nil }
        let mode: Mode
        if chatApps.contains(identifier) {
            mode = .paste
        } else if count != nil,
                  AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable) == .success,
                  writable.boolValue {
            mode = .direct
        } else {
            failure = Diagnostic.unsupported.rawValue
            guard editable == true else { return nil }
            mode = .paste
        }
        failure = nil
        return Destination(element: field, pid: app.processIdentifier,
                           state: state, mode: mode)
    }

    private static func characters(in element: AXUIElement, at offset: Int, count: Int) -> String? {
        guard offset >= 0, count > 0 else { return nil }
        var range = CFRange(location: offset, length: count)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &result) == .success else { return nil }
        return result as? String
    }

    @MainActor
    static func hasAccess(to identifier: String? = nil, prompt: Bool = false) -> Bool {
        let target = identifier.map { $0 as CFString } ?? kAXTrustedCheckTargetAllApplications
        var options: [String: Any] = [kAXTrustedCheckOptionTargetBundleIdentifier as String: target]
        if prompt { options["AXTrustedCheckOptionPrompt"] = true }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    @MainActor
    private func stillFocused() -> Bool {
        var failure: String?
        guard let current = Self.focused(failure: &failure) else { return false }
        return current.field == field && current.mode == mode &&
            current.hasReportedRange == hasReportedRange && current.state == state
    }

    static func returnLengthMatches(expected: Int?, reported: Int?) -> Bool {
        guard let expected, let reported else { return expected == reported }
        return abs(expected - reported) <= 2
    }

    var draft: String? { Self.attribute(element, kAXValueAttribute) as? String }

    /// Whether the app reports any contents for the field.
    var hasValue: Bool {
        (Self.attribute(element, kAXValueAttribute) as? String)?.isEmpty == false
    }

    /// Whether the text now appears more often than it did before the insertion.
    /// Nil when the app doesn't report its contents.
    func confirms(_ text: String, before: String?) -> Bool? {
        let value = Self.attribute(element, kAXValueAttribute) as? String
        // Some web editors report an empty value whatever they contain.
        guard let value, !value.isEmpty else { return nil }
        return FieldText.confirmsPaste(text, before: before, after: value)
    }

    /// Some web editors expose a text field but none of its contents, for example
    /// with screen reader support turned off. A paste there can't be confirmed.
    static func reportsNothing(value: String?, count: Int?, caret: Int?) -> Bool {
        (value ?? "").isEmpty && (count ?? 0) == 0 && (caret ?? 0) == 0
    }

    /// Apps whose last paste went into a field that stayed unreadable for the whole confirmation wait.
    @MainActor private static var unreadableApps = Set<pid_t>()
    @MainActor var isUnreadable: Bool { Self.unreadableApps.contains(pid) }

    static func insertedSpan(in value: String?, state: FieldState, size: Int) -> String? {
        guard let value, size > 0, state.selectedLength == 0, state.caret >= size else { return nil }
        let draft = value as NSString
        guard state.caret <= draft.length, state.length == nil || returnLengthMatches(expected: state.length, reported: draft.length) else { return nil }
        return draft.substring(with: NSRange(location: state.caret - size, length: size))
    }

    enum Outcome {
        case inserted(String, valueBefore: String?)
        case failed(String)
    }

    /// Never retry an ambiguous paste. A delayed delivery could duplicate it.
    @MainActor
    func insert(_ text: String, continuing: Bool, previous: String? = nil, matchCase: Bool = false,
                keepsCapital: (String) -> Bool = { _ in false },
                record: (DebugLog.Event) -> Void) async -> Outcome {
        let changed = Outcome.failed(Diagnostic.changed.rawValue)
        guard stillFocused() else { return changed }
        let caret = state.caret
        let reach = 24
        let before = Self.characters(in: element, at: max(0, caret - reach), count: min(reach, caret))
        let after = state.length == state.selectionEnd ? nil : Self.characters(in: element, at: state.selectionEnd, count: 8)
        let left = before?.last
        let right = after?.first
        var text = text
        if matchCase {
            // An unreadable field gives no text to the left, so go by how the last phrase ended.
            let startsSentence = before.map { SentenceCase.startsSentence(after: $0, reachedStart: caret <= reach) }
                ?? (continuing ? previous.flatMap { SentenceCase.startsSentence(after: $0, reachedStart: false) } : nil)
            if startsSentence == false { text = SentenceCase.lowercasingFirstWord(of: text, keepsCapital: keepsCapital) }
            if let after { text = SentenceCase.droppingFinalPeriod(of: text, before: after) }
        }
        let spaced: String
        if mode == .webPaste {
            let prefix = left.map { !$0.isWhitespace && !"([{".contains($0) } ?? continuing
            let suffix = right.map { $0.isLetter || $0.isNumber } ?? false
            spaced = (prefix ? " " : "") + text + (suffix ? " " : "")
        } else {
            spaced = FieldText.spaced(text, left: left, right: right, continuing: continuing && mode != .direct)
        }
        let valueBefore = draft
        if mode == .direct {
            guard stillFocused() else { return changed }
            record(.directWrite)
            return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString,
                                                spaced as CFString) == .success
                ? .inserted(spaced, valueBefore: valueBefore) : .failed(Diagnostic.rejected.rawValue)
        }

        guard CGPreflightPostEventAccess(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
        else { return .failed(Diagnostic.pastePermission.rawValue) }
        record(.pasteStarted)
        guard let paste = TemporaryPaste(spaced, on: .general) else {
            return .failed(Diagnostic.clipboard.rawValue)
        }
        guard stillFocused(), paste.isCurrent else {
            guard paste.restore() else { return .failed(Diagnostic.restore.rawValue) }
            return changed
        }
        // Paste only. A separate, explicit key request is required for Return.
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)

        record(.pastePosted)
        let expected = state.inserting(spaced)
        var confirmed = false
        let silent = mode == .webPaste && state.selectedLength == 0 &&
            Self.reportsNothing(value: valueBefore, count: state.length, caret: caret)
        // Waiting longer rarely helps once the app has shown that it doesn't report its contents.
        let deadline = ContinuousClock.now + .seconds(silent && isUnreadable ? 1 : 4)
        var delay = 50
        while ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { break }
            delay = min(200, delay + 15)
            guard paste.isCurrent else { break }
            let after = Self.selection(element)
            let count = Self.attribute(element, kAXNumberOfCharactersAttribute) as? Int
            if state.selectedLength > 0 && after?.length != 0 { continue }
            if mode == .webPaste || Self.chatApps.contains(
                NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "") {
                let current = draft
                if let valueBefore, let current, current != valueBefore,
                   Self.confirmsGeminiPhrase(spaced, before: valueBefore, after: current) {
                    confirmed = true
                    break
                }
                // A stale or unrelated visible draft must not authorize Return.
                if current?.isEmpty == false && valueBefore != nil { continue }
            }
            guard after?.location == expected.caret || (count != nil && count == expected.length) else { continue }
            let inserted = Self.characters(in: element, at: caret, count: spaced.utf16.count)
            if FieldText.confirmsPaste(spaced, origin: state, caret: after?.location,
                                       length: count, insertedRange: inserted) {
                confirmed = true
                break
            }
        }
        let assumed = !confirmed && silent && !Task.isCancelled && paste.isCurrent && Self.reportsNothing(
            value: draft, count: Self.attribute(element, kAXNumberOfCharactersAttribute) as? Int,
            caret: Self.selection(element)?.location)
        if assumed { Self.unreadableApps.insert(pid) } else if confirmed { Self.unreadableApps.remove(pid) }
        record(confirmed ? .pasteConfirmed : assumed ? .pasteAssumed : .pasteUnconfirmed)
        let skipped = !paste.isCurrent
        guard paste.restore() else {
            record(.clipboardRestoreFailed)
            return .failed(Diagnostic.restore.rawValue)
        }
        record(skipped ? .clipboardRestoreSkipped : .clipboardRestored)
        return confirmed || assumed ? .inserted(spaced, valueBefore: valueBefore) : .failed(Diagnostic.unconfirmed.rawValue)
    }
}
