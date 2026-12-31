import ServiceManagement
import AppKit
import Testing
import InkVoiceCore
@testable import InkVoiceApp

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
