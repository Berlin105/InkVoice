import ServiceManagement
import AppKit
import Testing
import InkVoiceCore
@testable import InkVoiceApp

@MainActor @Test func feedbackBeforeWordsAndThroughFinalization() {
    _ = NSApplication.shared
    let panel = PreviewPanel()
    let lavender = NSColor(srgbRed: 214/255, green: 191/255, blue: 1, alpha: 1)
    let blue = NSColor(srgbRed: 128/255, green: 216/255, blue: 1, alpha: 1)
    panel.layout("Listening…")
    #expect(panel.microphone.contentTintColor == lavender && panel.label.isHidden)
    panel.setListeningBrightness(false)
    let onset = PreviewFeedback(live: true, inSpeech: true, hearingSpeech: true,
                                finalizing: false, hasText: false, keysUnavailable: false)
    panel.layout(onset.status, activity: onset.microphone)
    #expect(panel.microphone.contentTintColor == blue && panel.microphone.alphaValue == 1)
    #expect(panel.label.stringValue == "Transcribing…" && !panel.label.isHidden)
    #expect(panel.content.string.isEmpty && !panel.copyButton.isEnabled)
    panel.setActivity(.listening)
    #expect(panel.microphone.contentTintColor == lavender)
    #expect(panel.label.stringValue == "Transcribing…")
    for live in [false, true] {
        let end = PreviewFeedback(live: live, inSpeech: !live, hearingSpeech: !live,
                                  finalizing: live, hasText: true, keysUnavailable: false)
        panel.layout(end.status, "Blue notebook", activity: end.microphone)
        #expect(panel.label.stringValue == "Finalizing…")
        #expect(panel.microphone.contentTintColor == lavender)
        #expect(panel.microphone.alphaValue == (live ? 0.65 : 1))
        #expect(panel.microphone.accessibilityLabel() == (live ? "Listening" : "Microphone off"))
        #expect(panel.content.string == "Blue notebook" && panel.copyButton.isEnabled)
    }
    let next = PreviewFeedback(live: true, inSpeech: true, hearingSpeech: true,
                               finalizing: true, hasText: false, keysUnavailable: false)
    panel.layout(next.status, activity: next.microphone)
    #expect(panel.label.stringValue == "Transcribing…")
    #expect(panel.microphone.contentTintColor == blue && panel.microphone.alphaValue == 1)
    #expect(panel.content.string.isEmpty)
    panel.layout("Listening…")
    #expect(panel.content.string.isEmpty && panel.microphone.contentTintColor == lavender)
}

@MainActor @Test func sealedPreviewKeepsLateResultsAndYieldsToNewSpeech() {
    var drafts = App.Drafts()
    let first = App.Draft(nil)
    drafts.current = first
    first.phrase.begin(1)
    first.phrase.update(1, speech: "Blue")
    _ = first.phrase.edit("notebook")
    drafts.seal()
    #expect(drafts.current == nil && drafts.finalizing)
    #expect(drafts.visible?.phrase.display.text == "Blue notebook")
    first.phrase.update(1, speech: "Light blue")
    #expect(drafts.visible?.phrase.display.text == "Light blue notebook")
    #expect(drafts.visible?.phrase.display.ranges == [NSRange(location: 11, length: 8)])
    let next = App.Draft(nil)
    drafts.current = next
    next.phrase.begin(2)
    #expect(drafts.visible === next && !drafts.finalizing)
    drafts.seal()
    drafts.delivered(first)
    next.phrase.update(2, speech: "Window")
    #expect(drafts.visible?.phrase.display.text == "Window")
    drafts.delivered(next)
    #expect(drafts.visible == nil && !drafts.finalizing)
}

@Test func recognitionTimingsUseOnlyFixedEventsAndSegmentNumbers() {
    var log = DebugLog()
    let start = Date(timeIntervalSince1970: 100)
    log.record(.speechDetected, segment: 1, now: start)
    #expect(log.lines.isEmpty)
    log.toggle(now: start)
    log.record(.speechDetected, segment: 1, now: start)
    log.record(.firstPreview, segment: 1, now: start.addingTimeInterval(0.5))
    log.record(.firstPreview, segment: 1, now: start.addingTimeInterval(1))
    log.record(.speechDetected, segment: 2, now: start.addingTimeInterval(2))
    log.record(.finalDecoded, segment: 1, now: start.addingTimeInterval(2.25))
    #expect(log.lines == ["0.000 s  enabled", "0.000 s  speechDetected segment=1",
                          "0.500 s  firstPreview segment=1", "2.000 s  speechDetected segment=2",
                          "2.250 s  finalDecoded segment=1"])
}

@MainActor
@Test func previewKeepsRecoverySeparateFromLiveInsertion() {
    _ = NSApplication.shared
    let preview = PreviewPanel()
    preview.setListeningBrightness(false)
    preview.layout("Listening…")
    #expect(preview.label.isHidden && !preview.microphone.isHidden)
    #expect(preview.microphone.alphaValue == 0.65)
    preview.setListeningBrightness(true)
    preview.layout("Listening…")
    #expect(preview.microphone.alphaValue == 1)
    let micFrame = preview.microphone.frame
    preview.setListeningBrightness(false)
    for status in ["Transcribing…", "Finalizing…", "Listening • Return/Escape keys unavailable"] {
        preview.layout(status)
        #expect(!preview.microphone.isHidden && !preview.label.isHidden)
        #expect(preview.microphone.frame == micFrame)
        #expect(preview.microphone.alphaValue == 0.65)
        #expect(preview.label.frame.minX > micFrame.maxX)
        #expect(preview.label.frame.midY == micFrame.midY)
        #expect(preview.label.frame.maxX < preview.insertButton.frame.minX)
        #expect(preview.label.stringValue == status)
    }
    preview.layout("Preparing")
    #expect(!preview.insertButton.isEnabled && !preview.copyButton.isEnabled)
    let text = String(repeating: "Synthetic phrase.\n", count: 40)
    preview.layout("Listening", text, canInsert: true)
    #expect(preview.panel.styleMask.contains(.nonactivatingPanel))
    #expect(preview.insertButton.isEnabled && preview.copyButton.isEnabled)
    #expect(preview.panel.frame.height == 266)
    #expect(preview.scroll.contentView.bounds.minY > 0)

    preview.layout("Sending…", sending: true)
    #expect(preview.microphone.isHidden && preview.label.isHidden)
    #expect(preview.panel.frame.size == NSSize(width: 190, height: 38))
    let tint = preview.panel.contentView?.subviews.compactMap { $0 as? NSBox }.first
    #expect(tint?.borderWidth == 0)
    #expect(preview.content.string.isEmpty && !preview.sendingLabel.isHidden)
    #expect(preview.closeButton.isHidden && preview.insertButton.isHidden && preview.copyButton.isHidden)

    preview.layout("Paused", "Held phrase", error: true, canInsert: true)
    #expect(preview.insertButton.isEnabled)
    preview.layout("Check draft", "Held phrase", error: true)
    #expect(!preview.microphone.isHidden && !preview.label.isHidden)
    #expect(preview.sendingLabel.isHidden && !preview.closeButton.isHidden)
    #expect(preview.copyButton.isEnabled && !preview.insertButton.isEnabled)
    #expect(preview.content.string == "Held phrase")
    #expect(!preview.panel.isVisible)
}

@MainActor
@Test func systemCanDecodeEachCueWithoutPlayback() throws {
    for samples in [Chimes.start(), Chimes.insert(), Chimes.send()] {
        let sound = try #require(NSSound(data: Chimes.wav(samples)))
        #expect(abs(sound.duration - Double(samples.count) / Chimes.rate) < 0.01)
    }
}

@Test @MainActor func buildFooterFormatsDateOrPreservesUnknownBuild() {
    #expect(App.versionLine(version: "1.2", build: "20260415.0902", branch: nil)
            == "Version 1.2 · 15 Apr 2026, 09:02")
    #expect(App.versionLine(version: "1.2", build: "dev", branch: "test")
            == "Version 1.2 · Build dev (test)")
}

@Test @MainActor func loginCheckmarkFollowsSystemStatus() {
    #expect(App.loginState(.enabled) == .on)
    #expect(App.loginState(.requiresApproval) == .mixed)
    #expect(App.loginState(.notRegistered) == .off)
    #expect(App.loginState(.notFound) == .off)
}
