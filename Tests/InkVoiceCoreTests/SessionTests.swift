import Testing
import InkVoiceCore

private let quiet = Array(repeating: Float(0), count: 1600)
private let voice = Array(repeating: Float(0.25), count: 1600)

@Test func speechIndicatorFollowsFramesWithoutEndingThePhrase() {
    var session = Session()
    let frame = [Float](repeating: 0, count: 512)
    #expect(!session.hearingSpeech)
    #expect(session.receive(frame, speech: true) == [.began])
    #expect(session.hearingSpeech)
    for _ in 0..<4 {
        #expect(session.receive(frame, speech: false).isEmpty)
        #expect(session.hearingSpeech)
    }
    #expect(session.receive(frame, speech: false).isEmpty)
    #expect(!session.hearingSpeech)
    #expect(session.receive(frame, speech: true).isEmpty)
    #expect(session.hearingSpeech)
    #expect(session.commit().count == 1)
    #expect(!session.hearingSpeech && session.listening)
    #expect(session.receive(frame, speech: true) == [.began])
    #expect(session.hearingSpeech)
    _ = session.stop()
    #expect(!session.hearingSpeech)
}

@Test func twoIndependentTimers() {
    var session = Session()
    #expect(session.receive(voice, speech: true) == [.began])
    for _ in 1..<20 { #expect(session.receive(quiet, speech: false).isEmpty) }
    #expect(session.receive(quiet, speech: false) == [.finalize(voice + Array(quiet + quiet + quiet.prefix(800)))])
    for _ in 21..<600 { #expect(session.receive(quiet, speech: false).isEmpty) }
    #expect(session.receive(quiet, speech: false) == [.ended])
    #expect(session.stop().isEmpty)
    #expect(session.receive(voice, speech: true).isEmpty)
}

@Test func resumeWhileFinalizingAndStop() {
    var session = Session(pauseSeconds: 0.5, timeoutSeconds: 5)
    _ = session.receive(voice, speech: true)
    for _ in 1...4 { _ = session.receive(quiet, speech: false) }
    #expect(session.receive(voice, speech: true).isEmpty)
    for _ in 1...4 { _ = session.receive(quiet, speech: false) }
    let first = session.receive(quiet, speech: false)
    guard case .finalize(let pcm) = first.first else { Issue.record("Missing first segment"); return }
    #expect(pcm.filter { $0 != 0 }.count == voice.count * 2)
    #expect(session.receive(voice, speech: true) == [.began])
    #expect(session.stop() == [.finalize(Array(repeating: 0, count: 4000) + voice), .ended])
    #expect(session.stop().isEmpty)
}

@Test func longSpeechClosesAtABreathWithoutLosingAudio() {
    var session = Session()
    for _ in 0..<450 { _ = session.receive(voice, speech: true) }
    for _ in 1..<5 { #expect(session.receive(quiet, speech: false).isEmpty) }
    guard case .finalize(let first)? = session.receive(quiet, speech: false).first
    else { Issue.record("Long speech stayed open"); return }
    #expect(first.count == 450 * 1600 + 4000)
    #expect(session.receive(voice, speech: true) == [.began])
    guard case .finalize(let second)? = session.stop().first else { Issue.record("Missing speech"); return }
    #expect(second.count == 4000 + 1600)
}

@Test func speechWithoutABreathIsBounded() {
    var session = Session()
    for _ in 1..<1200 { _ = session.receive(voice, speech: true) }
    let events = session.receive(voice, speech: true)
    guard case .finalize(let pcm)? = events.last else { Issue.record("Unbounded segment"); return }
    #expect(pcm.count == 1200 * 1600)
    #expect(session.receive(voice, speech: true) == [.began])
    #expect(session.stop() == [.finalize(voice), .ended])
}

@Test func silenceNeverStartsRecognition() {
    var session = Session(timeoutSeconds: 5)
    let events = (0..<50).flatMap { _ in session.receive(quiet, speech: false) }
    #expect(events == [.ended])
}

@Test func modifierChordIsNotATap() {
    var tap = CommandTap()
    func press(_ down: Bool, other: Bool = false) -> Bool {
        tap.modifier(down: down, otherModifiers: other)
    }
    #expect(!press(true))
    tap.cancel()
    #expect(!press(false))
    #expect(!press(true, other: true))
    #expect(!press(false))
    #expect(!press(true))
    #expect(press(false))
}

@Test func commitClosesSpeechAndKeepsListening() {
    var session = Session()
    #expect(session.commit().isEmpty)
    for _ in 0..<30 { _ = session.receive(voice, speech: true) }
    let events = session.commit()
    #expect(events == [.finalize(Array(repeating: Float(0.25), count: 30 * voice.count))])
    #expect(session.listening)
    #expect(session.commit().isEmpty)
}

@Test func emptyFinalIsNoiseOnlyWithoutPreview() {
    #expect(FinalReading("  ", preview: "") == .noise)
    #expect(FinalReading(nil, preview: "") == .failure(""))
    #expect(FinalReading("", preview: "Blue") == .failure("Blue"))
    #expect(FinalReading(nil, preview: "Blue") == .failure("Blue"))
    #expect(FinalReading("Blue sky", preview: "Blue") == .phrase("Blue sky"))
}

@Test func longHoldIsNotATap() {
    for duration in [CommandTap.maxHold - 0.01, CommandTap.maxHold, CommandTap.maxHold + 0.01] {
        var tap = CommandTap()
        _ = tap.modifier(down: true, otherModifiers: false, at: 0)
        let fired = tap.modifier(down: false, otherModifiers: false, at: duration)
        #expect(fired == (duration <= CommandTap.maxHold))
    }
}
