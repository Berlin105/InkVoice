import Testing
import InkVoiceCore

@Test func interruptedSessionKeepsQueuedSpeechInOrder() {
    var recovery = Recovery()
    recovery.retain("First phrase.")
    #expect(recovery.insertionSuspended)
    recovery.retain("Second phrase.")
    #expect(recovery.text == "First phrase. Second phrase.")
    let failed = recovery.copy { _ in false }
    #expect(!failed)
    var copied = ""
    let success = recovery.copy { copied = $0; return true }
    #expect(success)
    #expect(copied == "First phrase. Second phrase.")
    #expect(recovery.isEmpty)
    let duplicate = recovery.copy { _ in Issue.record("Unexpected second copy"); return true }
    #expect(!duplicate)
}

@Test func copyingDoesNotResumeAnInterruptedSession() {
    var recovery = Recovery()
    recovery.retain("The lantern went dark.")
    _ = recovery.copy { _ in true }
    #expect(recovery.insertionSuspended)
    recovery.retain("The door opened.")
    #expect(recovery.text == "The door opened.")
}

@Test func newSessionKeepsUncopiedSegmentsAndResetsInsertion() {
    var recovery = Recovery()
    recovery.retain("Old phrase.")
    recovery.beginSession()
    #expect(recovery.text == "Old phrase.")
    #expect(!recovery.insertionSuspended)
    recovery.retain("Current phrase.")
    #expect(recovery.text == "Old phrase. Current phrase.")
}
