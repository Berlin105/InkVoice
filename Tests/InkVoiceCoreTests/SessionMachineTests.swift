import Testing
import InkVoiceCore

private typealias Recording = SessionMachine<String>

private func listening() -> Recording {
    var state = Recording()
    state.begin()
    state.listen()
    return state
}

private func paused() -> Recording {
    var state = listening()
    let route = state.route(onset: "one", focused: nil)
    #expect(route == .hold)
    state.hold("A blue lantern.")
    return state
}

@Test func closingDuringPreparationBlocksLateStart() {
    var state = Recording()
    state.begin()
    #expect(state.phase == .preparing)
    state.close()
    state.listen()
    #expect(!state.live)
    #expect(state.closed)
    state.finish()
    state.begin()
    #expect(!state.closed)
}

@Test func eachPhraseFollowsTheFieldFocusedWhenReady() {
    var state = listening()
    #expect(state.route(onset: "one", focused: "two") == .insert)
    #expect(state.route(onset: "two", focused: "three") == .insert)
    #expect(state.route(onset: "three", focused: "three") == .insert)
    state.stop()
    #expect(state.route(onset: "three", focused: "one") == .insert)
    #expect(state.recovery.isEmpty)
}

@Test func liveHeldPhrasesFollowTheNextEditableFieldOnce() {
    var state = paused()
    #expect(state.route(onset: nil, focused: nil) == .hold)
    state.hold("Second.")
    #expect(state.takeHeld(focused: nil, working: false) == nil)
    #expect(state.takeHeld(focused: "two", working: true) == nil)
    #expect(state.takeHeld(focused: "two", working: false) == "A blue lantern. Second.")
    #expect(state.takeHeld(focused: "two", working: false) == nil)
}

@Test func finalPhraseCanBringHeldTextToANewField() {
    var state = paused()
    state.stop()
    #expect(state.route(onset: "one", focused: "two") == .insert)
    #expect(state.takeHeld(focused: "two", working: false, withFinalPhrase: true) == "A blue lantern.")
    state.finish()
    #expect(!state.paused)
    #expect(state.recovery.isEmpty)
}

@Test func stopWaitsForFinalResultsBeforeResuming() {
    var state = paused()
    state.stop()
    #expect(!state.live)
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    state.hold("Another.")
    state.finish()
    #expect(state.takeHeld(focused: "two", working: false) == nil)
    #expect(state.takeHeld(focused: "one", working: false) == "A blue lantern. Another.")
    #expect(state.recovery.isEmpty)
}

@Test func noFieldAtEitherPointRequiresManualRecovery() {
    var state = listening()
    #expect(state.route(onset: nil, focused: nil) == .recover)
    state.retain("First.")
    #expect(state.route(onset: "one", focused: "one") == .recover)
}

@Test func fieldCanGainFocusAfterSpeechStarts() {
    var state = listening()
    #expect(state.route(onset: nil, focused: "one") == .insert)
}

@Test func closingDiscardsHeldAndLateSpeech() {
    var state = paused()
    state.close()
    #expect(state.route(onset: "one", focused: "one") == .recover)
    state.retain("Second.")
    state.finish()
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    #expect(state.recovery.isEmpty)
}

@Test func holdingInAnotherFieldPreservesOlderTextForCopy() {
    var state = paused()
    state.stop()
    state.finish()
    state.begin()
    state.listen()
    #expect(state.route(onset: "two", focused: nil) == .hold)
    state.hold("New.")
    #expect(state.takeHeld(focused: "two", working: false) == "New.")
    #expect(state.recovery.text == "A blue lantern.")
}

@Test func ambiguousPasteCannotResumeAgain() throws {
    var state = paused()
    let delivery = state.takeHeld(focused: "one", working: false)
    let text = try #require(delivery)
    state.retain(text)
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    #expect(state.route(onset: "one", focused: "one") == .recover)
    #expect(state.recovery.text == text)
}

@Test func copyWhilePausedRemovesOnlyAfterSuccess() {
    var state = paused()
    let failed = state.copy { _ in false }
    #expect(!failed)
    #expect(!state.recovery.isEmpty)
    let copied = state.copy { $0 == "A blue lantern." }
    #expect(copied)
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    #expect(state.route(onset: "two", focused: "two") == .insert)
}

@Test func discardOnlyAfterCaptureAndFinalization() {
    var state = paused()
    state.discard()
    #expect(state.paused)
    state.stop()
    state.finish()
    state.discard()
    #expect(state.recovery.isEmpty)
    #expect(state.takeHeld(focused: "one", working: false) == nil)
}

@Test func dismissAfterFailureCannotRepopulateTheWarning() {
    var state = listening()
    state.retain("First draft.")
    state.stop()
    state.finish()
    state.close()
    state.retain("Late result.")
    state.hold("Another late result.")
    #expect(state.recovery.isEmpty)
    #expect(!state.paused)
    let copied = state.copy { _ in Issue.record("Unexpected clipboard write"); return true }
    #expect(!copied)
}

@Test func consecutiveFailuresStayInOrder() {
    var state = listening()
    var phrases = [String]()
    for phrase in ["Blue.", "Green.", "Red."] {
        state.retain(phrase)
        phrases.append(phrase)
        state.stop()
        state.finish()
        state.begin()
        #expect(state.recovery.text == phrases.joined(separator: " "))
        state.listen()
    }
}

@Test func freshSessionAfterEscapeCanInsertAndRecover() {
    var state = listening()
    state.close()
    state.retain("Cancelled.")
    state.finish()
    state.begin()
    state.listen()
    #expect(!state.cancelled)
    #expect(state.route(onset: "one", focused: "one") == .insert)
    state.retain("New phrase.")
    #expect(state.recovery.text == "New phrase.")
}

@Test func systemInterruptionPreventsDeliveryWithoutUserCancellation() {
    var state = paused()
    state.interrupt()
    state.retain("Second.")
    state.finish()
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    #expect(state.recovery.text == "A blue lantern. Second.")
    state.begin()
    #expect(state.recovery.text == "A blue lantern. Second.")
    #expect(!state.paused)
}

@Test func heldTextSurvivesAnInterveningSessionElsewhere() {
    var state = paused()
    state.finish()
    state.begin()
    state.listen()
    #expect(state.route(onset: "two", focused: "two") == .insert)
    #expect(state.takeHeld(focused: "one", working: false) == nil)
    state.finish()
    #expect(state.paused)
    #expect(state.takeHeld(focused: "one", working: false) == "A blue lantern.")
    #expect(!state.paused)
}

@Test func newSessionInSameFieldCanPrependHeldTextOnce() {
    var state = paused()
    state.finish()
    state.begin()
    state.listen()
    #expect(state.route(onset: "one", focused: "one") == .insert)
    #expect(state.takeHeld(focused: "one", working: false) == "A blue lantern.")
    #expect(state.takeHeld(focused: "one", working: false) == nil)
}
