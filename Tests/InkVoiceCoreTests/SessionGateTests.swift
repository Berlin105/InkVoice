import Testing
@testable import InkVoiceCore

@Suite struct SessionGateTests {
    private func afterEnd() -> SessionGate {
        var gate = SessionGate()
        gate.hasUnsent = true
        gate.hasHeldField = true
        return gate
    }

    @Test func heldTextWaitsUntilDecodingIsDone() {
        var gate = afterEnd()
        #expect(gate.mayInsertHeldAfterEnd)
        gate.decoding = true
        #expect(!gate.mayInsertHeldAfterEnd)
        gate.decoding = false
        gate.queued = true
        #expect(!gate.mayInsertHeldAfterEnd)
        gate.queued = false
        gate.pendingResults = 1
        #expect(!gate.mayInsertHeldAfterEnd)
    }

    @Test func heldTextIsNeverInsertedWhileListeningOrClosed() {
        var gate = afterEnd()
        gate.live = true
        #expect(!gate.mayInsertHeldAfterEnd)
        gate.live = false
        gate.closed = true
        #expect(!gate.mayInsertHeldAfterEnd)
    }

    @Test func heldTextNeedsAFieldAndText() {
        var gate = afterEnd()
        gate.hasHeldField = false
        #expect(!gate.mayInsertHeldAfterEnd)
        gate = afterEnd()
        gate.hasUnsent = false
        #expect(!gate.mayInsertHeldAfterEnd)
    }

    @Test func pausedResumeNeedsAListeningPausedIdleSession() {
        var gate = SessionGate()
        gate.paused = true
        gate.live = true
        gate.hasLastField = true
        #expect(gate.mayResumePaused)
        gate.live = false
        #expect(!gate.mayResumePaused)
        gate.live = true
        gate.paused = false
        #expect(!gate.mayResumePaused)
        gate.paused = true
        gate.pendingResults = 2
        #expect(!gate.mayResumePaused)
    }

    @Test func returnIsSentOnlyWhenNothingBlocksIt() {
        #expect(ReturnGate.check(hasProblem: false, hasUnsent: false, closed: false, quitting: false, targetIsFront: true) == .send)
        #expect(ReturnGate.check(hasProblem: false, hasUnsent: false, closed: false, quitting: false, targetIsFront: false) == .skip)
        #expect(ReturnGate.check(hasProblem: false, hasUnsent: false, closed: true, quitting: false, targetIsFront: true) == .skip)
        #expect(ReturnGate.check(hasProblem: true, hasUnsent: true, closed: false, quitting: false, targetIsFront: true) == .skip)
    }

    @Test func unsentTextBlocksReturnAndTheUserIsTold() {
        #expect(ReturnGate.check(hasProblem: false, hasUnsent: true, closed: false, quitting: false, targetIsFront: true) == .blockedByUnsent)
        #expect(ReturnGate.check(hasProblem: false, hasUnsent: true, closed: false, quitting: false, targetIsFront: false) == .blockedByUnsent)
    }

    @Test func setupConfirmationDoesNotInterrupt() {
        #expect(mayConfirmSetup(live: false, busy: false, sending: false, sendPending: false, microphoneAllowed: true, typingAllowed: true))
        #expect(!mayConfirmSetup(live: true, busy: false, sending: false, sendPending: false, microphoneAllowed: true, typingAllowed: true))
        #expect(!mayConfirmSetup(live: false, busy: false, sending: true, sendPending: false, microphoneAllowed: true, typingAllowed: true))
        #expect(!mayConfirmSetup(live: false, busy: false, sending: false, sendPending: true, microphoneAllowed: true, typingAllowed: true))
        #expect(!mayConfirmSetup(live: false, busy: false, sending: false, sendPending: false, microphoneAllowed: false, typingAllowed: true))
    }
}
