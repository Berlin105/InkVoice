import AppKit
import Testing
import InkVoiceCore
@testable import InkVoiceApp

@Test func lateSpeechStaysBeforeLiteralTyping() {
    var phrase = MixedPhrase()
    let ignored = !phrase.edit("outside")
    #expect(ignored)
    phrase.begin(1)
    phrase.update(1, speech: "Visit")
    let first = phrase.edit("Sky")
    #expect(first)
    let second = phrase.edit("Vale")
    #expect(second)
    phrase.begin(2)
    phrase.update(2, speech: "in spring")
    phrase.update(1, speech: "We visited 🏔️")
    let punctuation = phrase.edit("!")
    #expect(punctuation)
    let view = phrase.display
    #expect(view.text == "We visited 🏔️ SkyVale in spring!")
    #expect(view.ranges.map { (view.text as NSString).substring(with: $0) } == ["SkyVale", "!"])
}

@Test func editsSurviveFinalRecognition() {
    var phrase = MixedPhrase()
    phrase.begin(1)
    let typed = phrase.edit("Café🪶")
    #expect(typed)
    let removed = phrase.edit("")
    #expect(removed)
    phrase.update(1, speech: "Meet at")
    #expect(phrase.display.text == "Meet at Café")
    let continued = phrase.edit("  Blue")
    #expect(continued)
    #expect(phrase.display.text == "Meet at Café  Blue")
    phrase.begin(2)
    phrase.update(2, speech: "tomorrow.")
    let corrected = phrase.edit("")
    #expect(corrected)
    phrase.update(2, speech: "today.")
    #expect(phrase.display.text == "Meet at Café  Blue today")
}

@MainActor @Test func literalKeysRespectShortcuts() throws {
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
    event.keyboardSetUnicodeString(stringLength: 1, unicodeString: [65])
    event.flags = .maskShift
    #expect(ListeningKeys.literal(event, code: 0) == "A")
    #expect(ListeningKeys.literal(event, code: 51) == "")
    for flag: CGEventFlags in [.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn] {
        event.flags = flag
        #expect(ListeningKeys.literal(event, code: 0) == nil)
    }
}

@MainActor @Test func previewUsesTurquoiseOnlyForTypedText() throws {
    _ = NSApplication.shared
    let panel = PreviewPanel()
    panel.layout("Listening…", "A B", typed: [NSRange(location: 2, length: 1)])
    let storage = try #require(panel.content.textStorage)
    let turquoise = NSColor(srgbRed: 136/255, green: 243/255, blue: 237/255, alpha: 1)
    #expect(storage.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor == turquoise)
    #expect(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor != turquoise)
    panel.layout("Listening…", "A B")
    #expect(storage.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor != turquoise)
}

@Test func typingRestartsIdleTimeout() {
    var session = Session(timeoutSeconds: 5)
    let frames = [Float](repeating: 0, count: 48000)
    let initial = session.receive(frames, speech: false).isEmpty
    #expect(initial)
    session.typed()
    let extended = session.receive(frames, speech: false).isEmpty
    #expect(extended)
    let ended = session.receive(frames, speech: false) == [.ended]
    #expect(ended)
}
