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

@MainActor @Test func commandVPastesBetweenSpeechSegments() throws {
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true))
    event.flags = .maskCommand
    let item = NSPasteboardItem()
    let text = "Blue 🪶\n  Vale"
    item.setString(text, forType: .string)
    item.setString("<b>Blue</b>", forType: .html)
    let input = try #require(ListeningKeys.literal(event, code: 9) {
        ListeningKeys.pasteText(from: [item])
    })
    var phrase = MixedPhrase()
    phrase.begin(1)
    phrase.update(1, speech: "One two")
    let accepted = phrase.edit(input)
    #expect(accepted)
    phrase.begin(2)
    phrase.update(2, speech: "four")
    phrase.update(1, speech: "One two three")
    let view = phrase.display
    #expect(view.text == "One two three Blue 🪶\n  Vale four")
    #expect(view.ranges.map { (view.text as NSString).substring(with: $0) } == [text])
    #expect(item.string(forType: .html) == "<b>Blue</b>")
}

@MainActor @Test func textOnlyRichPasteFollowsTypedColonAndLateSpeech() throws {
    let text = "Blue notebook.\u{a0}\n\nSecond page.\n"
    let rich = NSAttributedString(string: text)
    let data = try #require(rich.rtfd(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    item.setData(data, forType: .rtfd)
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true))
    event.flags = .maskCommand
    var phrase = MixedPhrase()
    phrase.begin(1)
    phrase.update(1, speech: "Please")
    let typed = phrase.edit(": ")
    #expect(typed)
    let pasted = try #require(ListeningKeys.literal(event, code: 9) {
        ListeningKeys.pasteText(from: [item])
    })
    let accepted = phrase.edit(pasted)
    #expect(accepted)
    phrase.update(1, speech: "Please review")
    #expect(phrase.display.text == "Please review: " + text)
    #expect(phrase.display.ranges == [NSRange(location: 13, length: 2 + text.utf16.count)])
    #expect(item.data(forType: .rtfd) == data)
    item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    #expect(ListeningKeys.pasteText(from: [item]) == nil)
}

@MainActor @Test func richPasteWithAFileStaysInTheEditor() throws {
    let rich = NSAttributedString(string: "Caption")
    let wrapper = try #require(rich.rtfdFileWrapper(from: NSRange(location: 0, length: rich.length),
                                                   documentAttributes: [:]))
    wrapper.addRegularFile(withContents: Data([1]), preferredFilename: "sample.png")
    let item = NSPasteboardItem()
    item.setString("Caption", forType: .string)
    item.setData(try #require(wrapper.serializedRepresentation), forType: .rtfd)
    #expect(ListeningKeys.pasteText(from: [item]) == nil)
    let embedded = FileWrapper(regularFileWithContents: Data("{\\rtf1 Caption {\\pict 00}}".utf8))
    let package = FileWrapper(directoryWithFileWrappers: ["TXT.rtf": embedded])
    item.setData(try #require(package.serializedRepresentation), forType: .rtfd)
    #expect(ListeningKeys.pasteText(from: [item]) == nil)
}

@MainActor @Test func pasteLeavesAttachmentsAndProtectedItemsToEditor() {
    let text = NSPasteboardItem()
    text.setString("Before", forType: .string)
    let image = NSPasteboardItem()
    image.setData(Data([1]), forType: .png)
    #expect(ListeningKeys.pasteText(from: [image]) == nil)
    #expect(ListeningKeys.pasteText(from: [text, image]) == nil)
    for type: NSPasteboard.PasteboardType in [
        .png, .tiff, .init("public.jpeg"), .fileURL, .rtfd, .pdf,
        .init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType")
    ] {
        let item = NSPasteboardItem()
        item.setString("Caption", forType: .string)
        item.setData(Data([1]), forType: type)
        #expect(ListeningKeys.pasteText(from: [item]) == nil)
        #expect(ListeningKeys.pasteText(from: [text, item]) == nil)
    }
    let second = NSPasteboardItem()
    second.setString("  After\t", forType: .string)
    #expect(ListeningKeys.pasteText(from: [text, second]) == "Before\n  After\t")
    second.setString("", forType: .string)
    #expect(ListeningKeys.pasteText(from: [second]) == nil)
}

@MainActor @Test func pasteReadsOnlyOnPlainCommandVAndNeverDeletes() throws {
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true))
    func unexpectedRead() -> String? { Issue.record("Unexpected pasteboard read"); return nil }
    for flag: CGEventFlags in [.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn] {
        event.flags = [.maskCommand, flag]
        #expect(ListeningKeys.literal(event, code: 9, paste: unexpectedRead) == nil)
    }
    event.flags = .maskCommand
    #expect(ListeningKeys.literal(event, code: 8, paste: unexpectedRead) == nil)
    #expect(ListeningKeys.literal(event, code: 9, paste: { nil }) == nil)
    #expect(ListeningKeys.literal(event, code: 9, paste: { "" }) == nil)
    event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    #expect(ListeningKeys.literal(event, code: 9, paste: unexpectedRead) == nil)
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
