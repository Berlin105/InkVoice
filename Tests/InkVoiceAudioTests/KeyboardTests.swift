import AppKit
import Testing
@testable import InkVoiceApp

private extension ShortcutTracker {
    mutating func press(_ key: Shortcut, down: Bool, at time: TimeInterval,
                        live: Bool = true, insert: Bool = false) -> Action? {
        flagsChanged(code: key.keyCode, flags: down ? key.flag : [], time: time,
                     enabled: Set(Shortcut.allCases), live: live, insertOnTap: insert)
    }
}

@Test func shortcutsPersistAndInvalidValuesFallBack() throws {
    let name = "KeyboardTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(Shortcut.saved(in: defaults) == [.rightCommand])
    Shortcut.save([.rightOption, .leftOption], in: defaults)
    #expect(Shortcut.saved(in: defaults) == [.leftOption, .rightOption])
    defaults.set(["unknown"], forKey: "ShortcutKeys")
    #expect(Shortcut.saved(in: defaults) == [.rightCommand])
}

@Test func eachShortcutRequiresAnIsolatedTap() {
    for key in Shortcut.allCases {
        var tracker = ShortcutTracker()
        let down = tracker.press(key, down: true, at: 1)
        let up = tracker.press(key, down: false, at: 1.1)
        #expect(down == nil)
        #expect(up == .toggle)
        _ = tracker.press(key, down: true, at: 2)
        tracker.cancel()
        let cancelled = tracker.press(key, down: false, at: 2.1)
        #expect(cancelled == nil)
        _ = tracker.press(key, down: true, at: 3)
        let long = tracker.press(key, down: false, at: 4.1)
        #expect(long == nil)
    }
}

@Test func disabledKeysAndOverlappingOptionsAreIgnored() {
    var tracker = ShortcutTracker()
    for flags: NSEvent.ModifierFlags in [.option, []] {
        let result = tracker.flagsChanged(code: 58, flags: flags, time: 1, enabled: [.rightCommand],
                                          live: false, insertOnTap: false)
        #expect(result == nil)
    }
    for (code, flags): (UInt16, NSEvent.ModifierFlags) in [(58, .option), (61, .option), (58, .option), (61, [])] {
        let result = tracker.flagsChanged(code: code, flags: flags, time: 2, enabled: [.leftOption, .rightOption],
                                          live: false, insertOnTap: false)
        #expect(result == nil)
    }
}

@Test func doubleTapModeAcceptsAnyTwoEnabledKeysWhileLive() {
    var tracker = ShortcutTracker()
    func tap(_ key: Shortcut, at time: Double, live: Bool = true) -> ShortcutTracker.Action? {
        _ = tracker.press(key, down: true, at: time, live: live, insert: true)
        return tracker.press(key, down: false, at: time + 0.1, live: live, insert: true)
    }
    #expect(tap(.rightOption, at: 1, live: false) == .toggle)
    #expect(tap(.rightOption, at: 1.2) == .insert)
    #expect(tap(.leftOption, at: 1.4) == .toggle)
    #expect(tap(.leftOption, at: 2.4) == .insert)
    #expect(tap(.leftOption, at: 2.7) == .toggle)
}

@Test func panelAndKeyboardShareTheStopWindow() {
    var tracker = ShortcutTracker()
    func key(at time: Double) -> ShortcutTracker.Action? {
        _ = tracker.press(.leftOption, down: true, at: time - 0.05, insert: true)
        return tracker.press(.leftOption, down: false, at: time, insert: true)
    }
    func click(at time: Double) -> ShortcutTracker.Action {
        tracker.cancel() // Mouse down
        return tracker.insertTap(at: time)
    }
    #expect(key(at: 1) == .insert)
    #expect(click(at: 1.59) == .toggle)
    #expect(click(at: 2) == .insert)
    #expect(key(at: 2.4) == .toggle)
    #expect(click(at: 3) == .insert)
    #expect(click(at: 3.61) == .insert)
    #expect(click(at: 4) == .toggle)
}

@Test func onlyPlainOptedInChatReturnIsIntercepted() {
    #expect(ListeningAction.apps.contains("com.microsoft.VSCode"))
    #expect(ListeningAction.apps.contains("com.microsoft.VSCodeInsiders"))
    #expect(ListeningAction.apps.contains("com.google.Chrome.app.gdfaincndogidkdcdkhapmbffkckdkhn"))
    for code: Int64 in [36, 76] {
        for app in ListeningAction.apps {
            #expect(ListeningAction.resolve(code: code, flags: [], enabled: false, app: app) == nil)
            #expect(ListeningAction.resolve(code: code, flags: [], enabled: true, app: app) == .enter)
            for flag: CGEventFlags in [.maskShift, .maskControl, .maskCommand, .maskAlternate] {
                #expect(ListeningAction.resolve(code: code, flags: flag, enabled: true, app: app) == nil)
            }
        }
        for app in ["com.apple.TextEdit", "com.google.Chrome", "com.apple.Terminal"] {
            #expect(ListeningAction.resolve(code: code, flags: [], enabled: true, app: app) == nil)
        }
    }
    #expect(ListeningAction.resolve(code: 53, flags: [], enabled: false, app: nil) == .escape)
    #expect(ListeningAction.resolve(code: 53, flags: .maskCommand, enabled: true, app: nil) == nil)
    #expect(ListeningAction.resolve(code: 9, flags: [], enabled: true, app: "com.openai.chat") == nil)
}

@Test func autorepeatAndReleaseCannotTriggerAnotherSend() {
    var presses = KeyPresses()
    func key(_ down: Bool, _ repeated: Bool, _ action: ListeningAction?) -> KeyPresses.Result {
        presses.process(code: 36, down: down, repeated: repeated, action: action)
    }
    #expect(key(true, true, .enter) == .pass)
    #expect(key(true, false, .enter) == .perform(.enter))
    #expect(presses.awaitingRelease)
    #expect(key(true, true, nil) == .swallow)
    #expect(key(true, false, .enter) == .swallow)
    #expect(key(false, false, nil) == .swallow)
    #expect(!presses.awaitingRelease)
    #expect(key(false, false, nil) == .pass)
}

@Test func chromeReturnRequiresTheGeminiEditor() {
    for code: Int64 in [36, 76] {
        func key(_ url: String, enabled: Bool = true, flags: CGEventFlags = []) -> ListeningAction? {
            ListeningAction.resolve(code: code, flags: flags, enabled: enabled, app: "com.google.Chrome") {
                Destination.isGeminiPage(URL(string: url))
            }
        }
        let page = "https://gemini.google.com/app/example"
        #expect(key(page) == .enter)
        #expect(key(page, enabled: false) == nil)
        #expect(key(page, flags: .maskShift) == nil)
        for other in ["http://gemini.google.com", "https://gemini.google.com.example.org",
                      "https://example.org/gemini.google.com",
                      "https://gemini.google.com:444/app", "chrome://settings"] {
            #expect(key(other) == nil)
        }
    }
    #expect(!Destination.isGeminiPage(nil))
}

@Test func geminiWaitsForTheFinalPhrase() {
    #expect(!Destination.confirmsGeminiPhrase("blue sky", before: "a", after: "a blue"))
    #expect(!Destination.confirmsGeminiPhrase("blue", before: "blue", after: "blue!"))
    #expect(!Destination.confirmsGeminiPhrase("blue", before: nil, after: nil))
    #expect(Destination.confirmsGeminiPhrase(" blue sky", before: "a", after: "a blue\nsky"))
    #expect(Destination.confirmsGeminiPhrase("blue", before: "blue", after: "blue blue"))
}
