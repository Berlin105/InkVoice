import ApplicationServices
import Foundation
import Testing
import InkVoiceCore
@testable import InkVoiceApp

@Test func unsafeFieldsStayBlockedEvenInWebEditors() {
    for web in [true, false] {
        #expect(!Destination.acceptsField(role: kAXTextFieldRole, editable: true, web: web, secure: true, enabled: true))
        #expect(!Destination.acceptsField(role: kAXTextFieldRole, editable: true, web: web, secure: false, enabled: false))
        #expect(!Destination.acceptsField(role: kAXTextAreaRole, editable: false, web: web, secure: false, enabled: true))
        #expect(Destination.acceptsField(role: kAXTextAreaRole, editable: nil, web: web, secure: false, enabled: true))
    }
    #expect(!Destination.acceptsField(role: kAXGroupRole, editable: nil, web: true, secure: false, enabled: true))
    #expect(Destination.acceptsField(role: kAXGroupRole, editable: true, web: true, secure: false, enabled: true))
}

@Test func unverifiedSelectionsStayBlocked() {
    for chat in [true, false] {
        #expect(Destination.verifiedState(selection: CFRange(location: 1, length: 2), count: 4, chat: chat) == nil)
        #expect(Destination.verifiedState(selection: CFRange(location: 5, length: 0), count: 4, chat: chat) == nil)
        #expect(Destination.verifiedState(selection: nil, count: 4, chat: chat) == nil)
        #expect(Destination.verifiedState(selection: nil, count: nil, chat: chat) == nil)
    }
    #expect(Destination.verifiedState(selection: nil, count: 0, chat: false) == nil)
    #expect(Destination.verifiedState(selection: nil, count: 0, chat: true) == FieldState(caret: 0, length: 0))
}

@Test func deliveryUsesCurrentCaretAndSelectionEvenAcrossApps() {
    let element = AXUIElementCreateSystemWide()
    let start = Destination(element: element, pid: 1, state: FieldState(caret: 11, length: 11), mode: .direct)
    var session = SessionMachine<Destination.Field>()
    session.begin()
    session.listen()
    // Both phrases started at the end of "a blue kite". Move before "blue",
    // then highlight a different word in another editor during decoding.
    let moved = Destination(element: element, pid: 1, state: FieldState(caret: 2, length: 11), mode: .direct)
    let selected = Destination(element: element, pid: 2,
                               state: FieldState(caret: 2, length: 10, selectedText: "red"), mode: .paste)
    for focus in [moved, selected] {
        let plan = Destination.delivery("green", onset: start.field, focused: focus, session: &session)
        guard case .insert(let phrase, let target) = plan else {
            Issue.record("A valid focused editor should receive the phrase")
            return
        }
        #expect(target.field == focus.field)
        #expect(target.mode == focus.mode)
        #expect(target.state == focus.state)
        #expect(phrase == "green")
    }
    #expect(session.recovery.isEmpty)
}

@Test func liveSelectionReplacesOnlyTheCurrentRangeOnce() {
    let element = AXUIElementCreateSystemWide()
    var session = SessionMachine<Destination.Field>()
    session.begin()
    session.listen()
    let field = Destination(element: element, pid: 1,
                            state: FieldState(caret: 2, length: 11, selectedText: "blue"), mode: .direct)
    let plan = Destination.delivery("red", onset: field.field, focused: field, session: &session)
    guard case .insert(let phrase, let target) = plan else {
        Issue.record("Expected a replacement")
        return
    }
    let range = NSRange(location: target.state.caret, length: target.state.selectedLength)
    #expect(("a blue kite" as NSString).replacingCharacters(in: range, with: phrase) == "a red kite")
    #expect(target.state.inserting(phrase) == FieldState(caret: 5, length: 10))
}

@Test func caretUpdatesStayInTheSameFieldAndMode() {
    // Opaque handles only. No editor is read or written.
    let element = AXUIElementCreateSystemWide()
    let state = FieldState(caret: 1, length: 4)
    let original = Destination(element: element, pid: 1, state: state, mode: .direct)
    var next = original
    var other = Destination(element: element, pid: 2, state: state, mode: .direct)
    var changed = Destination(element: element, pid: 1, state: state, mode: .paste)
    next.follow(" sky", insertedAt: original)
    other.follow(" sky", insertedAt: original)
    changed.follow(" sky", insertedAt: original)
    #expect(next.state == FieldState(caret: 5, length: 8))
    #expect(other.state == state)
    #expect(changed.state == state)
}

@Test func verifiedSelectionsCanBeReplacedInNativeAndChatEditors() {
    for chat in [true, false] {
        let range = CFRange(location: 2, length: 4)
        let state = Destination.verifiedState(selection: range, count: 7, chat: chat, selectedText: "copy")
        #expect(state?.selectionEnd == 6)
        #expect(state?.inserting("move") == FieldState(caret: 6, length: 7))
        #expect(state != Destination.verifiedState(selection: range, count: 7, chat: chat, selectedText: "edit"))
        #expect(Destination.verifiedState(selection: range, count: 5, chat: chat, selectedText: "copy") == nil)
        #expect(Destination.verifiedState(selection: range, count: nil, chat: chat, selectedText: "copy") != nil)
        #expect(Destination.verifiedState(selection: range, count: 7, chat: chat, selectedText: "cat") == nil)
    }
}

@Test func returnAfterPreviewClearsChecksOnlyTheLastInsertion() {
    let state = FieldState(caret: 5, length: 10)
    let observed = Destination.insertedSpan(in: "go 🪶 next", state: state, size: 2)
    #expect(ReturnRequest<String>.confirms(expected: "🪶", observed: observed))
    #expect(!ReturnRequest<String>.confirms(expected: "go", observed: observed))
    #expect(Destination.insertedSpan(in: "go 🪶", state: state, size: 2) == nil)
    #expect(Destination.insertedSpan(in: nil, state: state, size: 2) == nil)
    #expect(Destination.insertedSpan(in: "go 🪶 next", state: state, size: 6) == nil)
}

@Test func debugLogIsOptInBoundedAndExpires() {
    var log = DebugLog()
    let start = Date.now
    log.record(.listening)
    #expect(log.lines.isEmpty)
    log.toggle(now: start)
    for _ in 0..<250 { log.record(.inserted) }
    #expect(log.lines.count == 200)
    log.record(.returnAfterInsertion, now: start.addingTimeInterval(18000))
    #expect(!log.enabled)
    #expect(log.lines.last?.hasSuffix("expired") == true)
    log.toggle()
    #expect(log.lines.count == 1)
    log.toggle()
    log.record(.returnPosted)
    #expect(log.lines.last?.hasSuffix("disabled") == true)
}

@Test func everyDiagnosticHasADistinctCodeAndTheLogMatchesThePanel() {
    var codes = Set<String>()
    var log = DebugLog()
    log.toggle()
    for issue in Diagnostic.allCases {
        let code = String(issue.rawValue.prefix(3))
        #expect(code.count == 3 && Int(code.dropFirst()) != nil)
        #expect(codes.insert(code).inserted)
        log.recordIssue(issue)
        #expect(log.lines.last?.hasSuffix(issue.rawValue) == true)
    }
}

@Test func returnAcceptsTwoUnitsOfLengthDriftInEitherDirection() {
    for reported in 25...29 {
        #expect(Destination.returnLengthMatches(expected: 27, reported: reported) == (25...29).contains(reported))
    }
    for length in [2, 3, 4] {
        let state = FieldState(caret: 2, length: length)
        #expect(Destination.insertedSpan(in: "go!", state: state, size: 2) == "go")
    }
    #expect(!Destination.returnLengthMatches(expected: 27, reported: nil))
    #expect(Destination.returnLengthMatches(expected: nil, reported: nil))
}

@Test func webEditorsCanOmitCaretAndSelectionText() {
    #expect(Destination.webState(selection: nil, count: nil) == FieldState(caret: 0, length: nil))
    let selected = Destination.webState(selection: CFRange(location: 3, length: 5), count: 8)
    #expect(selected.selectionEnd == 8)
    #expect(selected.inserting("red") == FieldState(caret: 6, length: 6))
}

@Test func maintenanceUsesTheSuppliedTimeForExpiryAndDeletion() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("events.log")
    var log = DebugLog(fileURL: file)
    let start = Date.now
    log.toggle(now: start)
    log.maintain(now: start.addingTimeInterval(17999))
    #expect(log.enabled)
    log.maintain(now: start.addingTimeInterval(18000))
    #expect(!log.enabled)
    #expect(log.lines.last?.hasSuffix("expired") == true)
    let date = try #require(file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    log.maintain(now: date.addingTimeInterval(86399))
    #expect(FileManager.default.fileExists(atPath: file.path))
    log.maintain(now: date.addingTimeInterval(86400))
    #expect(!FileManager.default.fileExists(atPath: file.path))
}

@Test func onlyFieldsWithoutAnyReadingSkipConfirmation() {
    #expect(Destination.reportsNothing(value: "", count: 0, caret: 0))
    #expect(Destination.reportsNothing(value: nil, count: nil, caret: nil))
    #expect(!Destination.reportsNothing(value: "draft", count: nil, caret: nil))
    #expect(!Destination.reportsNothing(value: nil, count: 5, caret: nil))
    #expect(!Destination.reportsNothing(value: "", count: 0, caret: 5))
}

@Test @MainActor func reopeningIsOfferedOnlyWhenARestartCanHelp() {
    func offers(posting: Bool = false, allApps: Bool = false, someApps: Bool = true, trustedAtLaunch: Bool = false) -> Bool {
        App.needsReopen(posting: posting, allApps: allApps, someApps: someApps, trustedAtLaunch: trustedAtLaunch)
    }
    #expect(offers(allApps: true))
    #expect(offers())
    #expect(!offers(trustedAtLaunch: true))
    #expect(!offers(someApps: false))
    #expect(!offers(posting: true, allApps: true))
}
