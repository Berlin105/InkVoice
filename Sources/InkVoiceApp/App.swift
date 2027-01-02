import AppKit
import AVFoundation
import Carbon.HIToolbox
import ServiceManagement
#if INKVOICE_UPDATES
import Sparkle
#endif
import InkVoiceCore
import LocalSpeech

private actor Decoder {
    private var engine: Recognizer?

    func load(_ model: URL) throws {
        if engine == nil { engine = try Recognizer(model: model) }
    }

    func unload() { engine = nil }

    func decode(_ audio: [Float]) throws -> String {
        guard let engine else { throw SpeechFailure.load }
        return try engine.recognize(audio)
    }
}

@main
@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    #if INKVOICE_UPDATES
    private var updates: SPUStandardUpdaterController?
    private var checkItem = NSMenuItem()
    private var autoCheck = NSMenuItem()
    private var autoInstall = NSMenuItem()

    private var updateSafe: Bool {
        !busy && !live && recovery.isEmpty && returnTask == nil &&
            !enterRequest.pending && !quitPending && NSApp.modalWindow == nil
    }

    private func addUpdates() {
        guard !CommandLine.arguments.contains("--demo"),
              !CommandLine.arguments.contains("--check-access") else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false,
            updaterDelegate: self, userDriverDelegate: nil)
        updates = controller
        controller.startUpdater()
        menu.addItem(.separator())
        checkItem = action("Check for Updates…", #selector(checkUpdates))
        autoCheck = action("Automatically Check for Updates", #selector(toggleChecks))
        autoInstall = action("Automatically Install Updates", #selector(toggleInstalls))
        menu.addItem(.separator())
    }

    @objc private func checkUpdates() {
        guard updateSafe else { NSSound.beep(); return }
        updates?.checkForUpdates(nil)
    }

    @objc private func toggleChecks() {
        guard let updater = updates?.updater else { return }
        if updater.automaticallyChecksForUpdates { updater.automaticallyDownloadsUpdates = false }
        updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func toggleInstalls() {
        guard let updater = updates?.updater, updater.automaticallyChecksForUpdates else { return }
        updater.automaticallyDownloadsUpdates.toggle()
    }
    #endif

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let preview = PreviewPanel()
    private let mic = Microphone()
    private let decoder = Decoder()
    private let menu = NSMenu()
    private lazy var dictionary = PersonalDictionary()
    private var dictionaryStatus = NSMenuItem()
    private var defaultLocationItem = NSMenuItem()
    private var loginItem = NSMenuItem()
    private var startItem = NSMenuItem()
    private var shortcuts = Shortcut.saved()
    private var tracker = ShortcutTracker()
    private let shortcutMenu = NSMenu()
    private let keys = ListeningKeys()
    private var streamInUse: LocalSpeech.Stream?
    private var enterRequest = ReturnRequest<pid_t>()
    private var returnTask: Task<Void, Never>?
    private var returnField: AXUIElement?
    private var enterParent = NSMenuItem()
    private var enterCaption: NSTextField?
    private var lastPhrase = ""
    private var valueBefore: String?
    private var insertionSeen = false
    private var insertionWatcher: Task<Void, Never>?
    private var keysUnavailable = false
    private var insertOnTap = UserDefaults.standard.bool(forKey: "InsertOnTap")
    private var enterSends = UserDefaults.standard.bool(forKey: "SendVerifiedReturn")
    private var enterItem = NSMenuItem()
    private var monitors = [Any]()
    private var session = SessionMachine<Destination.Field>()
    private var live: Bool { session.live }
    private var busy: Bool { session.phase != .idle || decoding || unloading }
    private var unloading = false
    private var quitPending = false
    private var watcher: Task<Void, Never>?
    private var lastAudio = ContinuousClock.now
    private var segment = 0
    private var inSpeech = false
    private var target: Destination.Field?
    private var lastInsertion: Destination?
    final class Draft {
        var phrase = MixedPhrase()
        let field: Destination.Field?
        var failed = false
        init(_ field: Destination.Field?) { self.field = field }
    }
    struct Drafts {
        var current: Draft?
        private var sealed: Draft?
        var visible: Draft? { current ?? sealed }
        var finalizing: Bool { current == nil && sealed != nil }

        // Keep a sealed phrase visible without letting new typing modify it.
        mutating func seal() {
            guard let current else { return }
            sealed = current
            self.current = nil
        }

        mutating func delivered(_ group: Draft) {
            if sealed === group { sealed = nil }
        }
    }
    private var drafts = Drafts()
    private var typingTimer: Task<Void, Never>?
    private var typingPause = 2.0
    private var lastReading = [Int: String]()
    private var recovery: Recovery { session.recovery }
    private var icons = [NSImage]()
    private var blinker: Timer?
    private var discardItem = NSMenuItem()
    private var soundsItem = NSMenuItem()
    private var followItem = NSMenuItem()
    private var caseItem = NSMenuItem()
    private static let matchCaseKey = "MatchSentenceCase"
    private var debugLog = DebugLog(fileURL: DebugLog.defaultURL)
    private var debugItem = NSMenuItem()
    private var secureItem = NSMenuItem()
    private var logTimer: Timer?
    private let cues = DictationSounds()
    private var copyItem = NSMenuItem()
    private var copyLastItem = NSMenuItem()
    private var lastText = ""
    private var firstInsertion = true
    private var failureReason: String?
    private var problem: String? {
        didSet {
            if let problem, let issue = Diagnostic(rawValue: problem) { debugLog.recordIssue(issue) }
        }
    }
    private var finishing = 0

    private struct Job {
        let id: Int
        let pcm: [Float]
        let final: Bool
        let group: Draft
        let flush: Bool
        let failure: String?
    }
    private var queue = [Job]()
    private var decoding = false
    private var released = false
    private var reopening = false
    private let trustedAtLaunch = AXIsProcessTrusted()

    static func main() {
        if CommandLine.arguments.contains("--quit") {
            for running in NSRunningApplication.runningApplications(withBundleIdentifier: "local.inkvoice.prototype")
            where running.processIdentifier != getpid() {
                guard running.terminate() else {
                    print("Save any pending dictation and quit InkVoice before updating.")
                    exit(1)
                }
            }
            return
        }
        if CommandLine.arguments.contains("--access-status") {
            print("Microphone authorized:", AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
            print("Accessibility authorized:", AXIsProcessTrusted())
            print("TextEdit authorized:", Destination.hasAccess(to: "com.apple.TextEdit"))
            print("Post events authorized:", CGPreflightPostEventAccess())
            return
        }
        let application = NSApplication.shared
        UserDefaults.standard.register(defaults: ["InsertOnTap": true, PreviewPanel.followKey: true, Self.matchCaseKey: true, "NSStatusItem Preferred Position InkVoice": 150.0])
        let delegate = App()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.autosaveName = "InkVoice"
        menu.delegate = self
        secureItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        secureItem.isEnabled = false
        checkSecureInput()
        item.menu = menu
        startItem = action("Start dictation", #selector(toggle))
        copyLastItem = action("Copy last dictation", #selector(copyLast))
        copyItem = action("Copy unsent text", #selector(copyPending))
        discardItem = action("Discard unsent text", #selector(discard))
        menu.addItem(.separator())
        addKeyboardMenu()
        addDictionaryMenu()
        soundsItem = action("Sounds", #selector(toggleSounds))
        soundsItem.state = cues.enabled ? .on : .off
        followItem = action("Panel Follows Text Cursor", #selector(toggleFollow))
        followItem.state = UserDefaults.standard.bool(forKey: PreviewPanel.followKey) ? .on : .off
        caseItem = action("Match Capitals to Sentence", #selector(toggleMatchCase))
        caseItem.state = UserDefaults.standard.bool(forKey: Self.matchCaseKey) ? .on : .off
        menu.addItem(.separator())
        loginItem = action("Open at Login", #selector(toggleLogin))
        action("Permissions…", #selector(showPermissions))
        #if INKVOICE_UPDATES
        addUpdates()
        #endif
        let developer = NSMenu()
        let developerItem = menu.addItem(withTitle: "Developer", action: nil, keyEquivalent: "")
        developerItem.submenu = developer
        developerItem.attributedTitle = NSAttributedString(string: "Developer", attributes: [
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        debugItem = developer.addItem(withTitle: "Debug log", action: #selector(toggleLog), keyEquivalent: "")
        debugItem.target = self
        developer.addItem(withTitle: "Show log…", action: #selector(showLog), keyEquivalent: "").target = self
        developer.addItem(withTitle: "Show log in Finder", action: #selector(revealLog), keyEquivalent: "").target = self
        debugLog.maintain()
        logTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let wasEnabled = self.debugLog.enabled
                self.debugLog.maintain()
                self.checkSecureInput()
                if wasEnabled != self.debugLog.enabled { self.refresh() }
            }
        }
        preview.insertButton.target = self
        preview.insertButton.action = #selector(insertNow)
        preview.copyButton.target = self
        preview.copyButton.action = #selector(copyVisible)
        preview.closeButton.target = self
        preview.closeButton.action = #selector(closePreview)
        menu.addItem(.separator())
        action("Quit InkVoice", #selector(quit))
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        menu.addItem(.separator())
        let line = Self.versionLine(version: version, build: build, branch: info?["InkVoiceBranch"] as? String)
        menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
        if let quill = NSImage(named: "InkVoiceTemplate") {
            quill.isTemplate = false
            icons = [quill,
                     Self.menuIcon(quill, tile: 0xD0_26_26, quill: 0xFFFFFF),
                     Self.menuIcon(quill, tile: 0x8A_1A_1A, quill: 0xFFFFFF)]
            item.button?.image = icons[0]
            item.button?.imagePosition = .imageLeading
        }
        refresh()
        if CommandLine.arguments.contains("--demo") {
            session.begin()
            Task { await run(demo: true) }
        } else {
            installMonitors()
            observeInterruptions()
            if CommandLine.arguments.contains("--check-access") {
                Task { self.permissions() }
            } else if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined ||
                        (!AXIsProcessTrusted() && !UserDefaults.standard.bool(forKey: "SetupShown")) {
                showPermissions()
            }
        }
    }

    static func versionLine(version: String, build: String, branch: String?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyyMMdd.HHmm"
        var stamp = "Build \(build)"
        if let date = formatter.date(from: build) {
            formatter.dateFormat = "d MMM yyyy, HH:mm"
            stamp = formatter.string(from: date)
        }
        return "Version \(version) · \(stamp)" + (branch.map { " (\($0))" } ?? "")
    }

    private func checkSecureInput() {
        let active = IsSecureEventInputEnabled()
        let changed = secureItem.isHidden == active
        secureItem.isHidden = !active
        if active {
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            let name = (session?["kCGSSessionSecureInputPID"] as? NSNumber)
                .flatMap { NSRunningApplication(processIdentifier: $0.int32Value)?.localizedName }
            let owner = name.map { " (\($0))" } ?? ""
            secureItem.title = "⚠︎ Secure Keyboard Entry is on\(owner). The shortcut may not respond."
        }
        if changed { refresh() }
    }

    private func updateIndicators() {
        let title = NSMutableAttributedString(string: icons.isEmpty ? (live ? "🔴 IV" : "IV") : "")
        var labels = ["InkVoice"]
        if live { labels.append("listening") }
        if !live && !secureItem.isHidden {
            title.append(NSAttributedString(string: "⚠︎", attributes: [.foregroundColor: NSColor.systemOrange]))
            labels.append("Secure Keyboard Entry is on")
        }
        if debugLog.enabled {
            let palette = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let symbol = NSImage(systemSymbolName: "ladybug.fill", accessibilityDescription: "Debug log")
            if let image = symbol?.withSymbolConfiguration(palette) {
                let bug = NSTextAttachment()
                bug.image = image
                title.append(NSAttributedString(attachment: bug))
            } else {
                title.append(NSAttributedString(string: " Log"))
            }
            labels.append("debug log on")
        }
        item.button?.attributedTitle = title
        item.button?.setAccessibilityLabel(labels.joined(separator: ", "))
    }

    private static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    /// Keep the recording tile the same size as the idle artwork.
    private static func menuIcon(_ template: NSImage, tile: Int, quill color: Int) -> NSImage {
        let quill = NSImage(size: template.size, flipped: false) { rect in
            template.draw(in: rect)
            Self.color(color).set()
            rect.fill(using: .sourceIn)
            return true
        }
        let size = template.size
        let icon = NSImage(size: size, flipped: false) { rect in
            Self.color(tile).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
            quill.draw(in: rect.insetBy(dx: 2, dy: 2))
            return true
        }
        icon.isTemplate = false
        return icon
    }

    /// While listening the tile turns red and pulses slowly.
    private func updateRecordingIcon() {
        guard icons.count == 3 else { return }
        let pulse = live && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if pulse && blinker != nil { return }
        blinker?.invalidate()
        blinker = nil
        preview.setListeningBrightness(true)
        item.button?.image = icons[live ? 1 : 0]
        guard pulse else { return }
        var bright = true
        blinker = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                bright.toggle()
                self?.preview.setListeningBrightness(bright)
                self?.item.button?.image = self?.icons[bright ? 1 : 2]
            }
        }
    }

    @objc private func toggleLog() {
        if !debugLog.enabled {
            let alert = NSAlert()
            alert.messageText = "Turn on the Debug Log?"
            alert.informativeText = "InkVoice saves event timings, phrase numbers and numeric lengths locally. Logging stops after five hours. InkVoice clears the file after 24 hours off."
            alert.addButton(withTitle: "Turn On")
            alert.addButton(withTitle: "Cancel")
            guard present(alert) == .alertFirstButtonReturn else { return }
        }
        debugLog.toggle()
        refresh()
    }

    @objc private func revealLog() {
        debugLog.maintain()
        let url = DebugLog.defaultURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let alert = NSAlert()
            alert.messageText = "No debug log file"
            present(alert)
        }
    }

    @objc private func showLog() {
        let alert = NSAlert()
        alert.messageText = debugLog.enabled ? "Debug log recording" : "Debug log off"
        alert.informativeText = "The file is kept locally and cleared after 24 hours off."
        if debugLog.writeFailed { alert.informativeText = "InkVoice could not write or remove the local log file." }
        let view = NSTextView.scrollableTextView()
        view.frame.size = NSSize(width: 380, height: 240)
        if let text = view.documentView as? NSTextView {
            text.isEditable = false
            text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            text.string = debugLog.lines.isEmpty ? "No events recorded" : debugLog.lines.joined(separator: "\n")
            text.scrollToEndOfDocument(nil)
        }
        alert.accessoryView = view
        present(alert)
    }

    @objc private func toggleSounds() {
        cues.enabled.toggle()
        soundsItem.state = cues.enabled ? .on : .off
    }

    @objc private func toggleFollow() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: PreviewPanel.followKey), forKey: PreviewPanel.followKey)
        followItem.state = defaults.bool(forKey: PreviewPanel.followKey) ? .on : .off
    }

    @objc private func toggleMatchCase() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Self.matchCaseKey), forKey: Self.matchCaseKey)
        caseItem.state = defaults.bool(forKey: Self.matchCaseKey) ? .on : .off
    }

    @objc private func insertNow() {
        guard live, problem == nil else { return }
        let time = NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime
        switch tracker.insertTap(at: time) {
        case .toggle: stop()
        case .insert: commitPhrase()
        }
    }

    private func commitPhrase() {
        guard live, let streamInUse else { return }
        process(streamInUse.commit(), demo: false)
        sealDraft()
        if session.paused { resumeIfBack() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if released {
            if debugLog.enabled { debugLog.toggle() }
            if reopening { Self.openAfterExit(Bundle.main.bundleURL) }
            return .terminateNow
        }
        guard !unloading else { return .terminateCancel }
        cancelReturn()
        if busy {
            quitPending = true
            if session.phase == .preparing { session.interrupt() }
            stop()
            return .terminateCancel
        }
        if !recovery.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Unsent text is still in InkVoice"
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Copy and Quit")
            alert.addButton(withTitle: "Discard and Quit")
            switch present(alert) {
            case .alertSecondButtonReturn:
                copyPending()
                guard recovery.isEmpty else { reopening = false; return .terminateCancel }
            case .alertThirdButtonReturn: discard()
            default: reopening = false; return .terminateCancel
            }
        }
        closePreview()
        // AppKit exits before releasing the delegate. Release the native context
        // before ggml's global Metal objects are torn down.
        unloading = true
        Task {
            await decoder.unload()
            released = true
            sender.terminate(nil)
        }
        return .terminateCancel
    }

    @discardableResult
    private func action(_ name: String, _ selector: Selector) -> NSMenuItem {
        let entry = menu.addItem(withTitle: name, action: selector, keyEquivalent: "")
        entry.target = self
        return entry
    }

    private func addDictionaryMenu() {
        let submenu = NSMenu()
        dictionaryStatus = submenu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        submenu.addItem(.separator())
        for (title, selector) in [("Add word…", #selector(addDictionaryWord)),
                                  ("Remove filler words…", #selector(addFillerWords)),
                                  ("Edit dictionary file…", #selector(editDictionary))] {
            submenu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
        }
        submenu.addItem(.separator())
        submenu.addItem(withTitle: "Choose dictionary location…", action: #selector(chooseDictionaryLocation),
                        keyEquivalent: "").target = self
        defaultLocationItem = submenu.addItem(withTitle: "Use default location", action: #selector(useDefaultDictionaryLocation),
                                              keyEquivalent: "")
        defaultLocationItem.target = self
        let entry = NSMenuItem(title: "Personal dictionary", action: nil, keyEquivalent: "")
        entry.submenu = submenu
        menu.addItem(entry)
    }

    @objc private func addDictionaryWord() { dictionary.addWord() }
    @objc private func addFillerWords() { dictionary.addFillerWords() }
    @objc private func editDictionary() { dictionary.edit() }
    @objc private func chooseDictionaryLocation() { dictionary.chooseLocation() }
    @objc private func useDefaultDictionaryLocation() { dictionary.useDefaultLocation() }

    static func loginState(_ status: SMAppService.Status) -> NSControl.StateValue {
        switch status {
        case .enabled: return .on
        case .requiresApproval: return .mixed
        default: return .off
        }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        defer { loginItem.state = Self.loginState(service.status) }
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems(); return
            default: try service.register()
            }
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { present(NSAlert(error: error)) }
    }

    private var accessTask: Task<Void, Never>?
    private var readyTask: Task<Void, Never>?

    private func waitForAccess() {
        guard accessTask == nil else { return }
        accessTask = Task {
            while !AXIsProcessTrusted() {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
            accessTask = nil
            installMonitors()
            if needsReopen { confirmWhenReady() }
        }
    }

    /// A process started before access was granted keeps its old event-posting denial until it restarts.
    private var needsReopen: Bool {
        Self.needsReopen(posting: CGPreflightPostEventAccess(), allApps: Destination.hasAccess(),
                         someApps: AXIsProcessTrusted(), trustedAtLaunch: trustedAtLaunch)
    }

    /// With per-app access, only offer this once. Restarting again would not change the answer.
    static func needsReopen(posting: Bool, allApps: Bool, someApps: Bool, trustedAtLaunch: Bool) -> Bool {
        !posting && (allApps || (someApps && !trustedAtLaunch))
    }

    private func reopen() {
        reopening = true
        NSApp.terminate(nil)
    }

    /// Opening a running app only activates it, so wait for this process to exit first.
    private static func openAfterExit(_ app: URL) {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"",
                            "sh", String(getpid()), app.path]
        try? helper.run()
    }

    private func confirmWhenReady() {
        readyTask?.cancel()
        readyTask = Task {
            let deadline = ContinuousClock.now.advanced(by: .seconds(600))
            while ContinuousClock.now < deadline {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard !quitPending, NSApp.modalWindow == nil,
                      mayConfirmSetup(live: live, busy: busy, sending: returnTask != nil,
                                      sendPending: enterRequest.pending,
                                      microphoneAllowed: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                                      typingAllowed: Destination.hasAccess() || Destination.hasAccess(to: "com.apple.TextEdit")) else { continue }
                if monitors.isEmpty { installMonitors() }
                let alert = NSAlert()
                if needsReopen {
                    alert.messageText = "Reopen InkVoice to finish"
                    alert.informativeText = "Access is enabled. InkVoice needs to restart before it can paste text."
                    alert.addButton(withTitle: "Reopen InkVoice")
                    alert.addButton(withTitle: "Later")
                    if present(alert) == .alertFirstButtonReturn { reopen() }
                    return
                }
                alert.messageText = "InkVoice is ready"
                alert.informativeText = "Open a blank TextEdit document and choose Start dictation from the quill menu. Double-tap Right Command to finish."
                present(alert)
                return
            }
        }
    }

    @discardableResult
    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        return alert.runModal()
    }

    @objc private func showPermissions() {
        readyTask?.cancel()
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status != .authorized {
            let alert = NSAlert()
            alert.messageText = "1 of 2 · Set up your microphone"
            alert.informativeText = "InkVoice processes speech on this Mac. Recording starts only when you start dictation. " +
                (status == .notDetermined ? "Choose Continue, then Allow in the macOS prompt." :
                    "In Privacy & Security → Microphone, enable InkVoice. Then choose Permissions… from the quill menu to continue.")
            alert.addButton(withTitle: status == .notDetermined ? "Continue" : "Open Microphone Settings")
            alert.addButton(withTitle: "Later")
            guard present(alert) == .alertFirstButtonReturn else { return }
            if status == .notDetermined {
                Task {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                    showPermissions()
                }
            } else {
                openPrivacyPane("Privacy_Microphone")
            }
            return
        }

        UserDefaults.standard.set(true, forKey: "SetupShown")
        installMonitors()
        let all = Destination.hasAccess()
        let textEdit = Destination.hasAccess(to: "com.apple.TextEdit")
        let stale = needsReopen
        let alert = NSAlert()
        alert.messageText = "2 of 2 · Choose where to dictate"
        alert.informativeText = """
        Microphone: enabled
        TextEdit: \(textEdit ? "allowed" : "off")
        Shortcut monitors: \(monitors.count == 2 ? "installed" : "unavailable")
        All apps: \(all ? "allowed" : "off")
        Post events: \(stale ? "off • Reopen InkVoice" : CGPreflightPostEventAccess() ? "allowed" : "off")

        InkVoice needs permission to insert text. In Privacy & Security → System & App Protection Override, add InkVoice with + and select only the apps you want. Try TextEdit first. Choose At Any Time for ongoing access, then Done.

        Open a blank document and choose Start dictation from the quill menu. Return to Permissions… to check access.
        """
        alert.addButton(withTitle: stale ? "Reopen InkVoice" : "Open System Settings")
        alert.addButton(withTitle: "Done")
        alert.addButton(withTitle: "Check TextEdit…")
        alert.addButton(withTitle: "Check ChatGPT…")
        switch present(alert) {
        case .alertFirstButtonReturn where stale: reopen()
        case .alertFirstButtonReturn:
            openPrivacyPane("Privacy_Accessibility")
            if !all && !textEdit { confirmWhenReady() }
        case .alertThirdButtonReturn: permissions()
        case NSApplication.ModalResponse(rawValue: 1003): chatGPTAccess()
        default: break
        }
    }

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        #if INKVOICE_UPDATES
        if let updater = updates?.updater {
            checkItem.isEnabled = updateSafe && updater.canCheckForUpdates
            autoCheck.state = updater.automaticallyChecksForUpdates ? .on : .off
            autoInstall.state = updater.automaticallyDownloadsUpdates ? .on : .off
            autoInstall.isEnabled = updater.automaticallyChecksForUpdates && updater.allowsAutomaticUpdates
        }
        #endif
        loginItem.state = Self.loginState(SMAppService.mainApp.status)
        dictionary.reloadIfChanged()
        dictionaryStatus.title = dictionary.status
        defaultLocationItem.isHidden = !dictionary.usesCustomLocation
    }

    private func installMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        guard AXIsProcessTrusted() else { waitForAccess(); return }
        accessTask?.cancel()
        accessTask = nil
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.observe(event)
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.observe(event)
            return event
        }) { monitors.append(local) }
    }

    private func addKeyboardMenu() {
        let parent = menu.addItem(withTitle: "Shortcut keys", action: nil, keyEquivalent: "")
        parent.submenu = shortcutMenu
        rebuildShortcuts()
        enterParent = menu.addItem(withTitle: "Enter sends", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        enterItem = submenu.addItem(withTitle: "Turn off", action: #selector(toggleEnter), keyEquivalent: "")
        enterItem.target = self
        submenu.addItem(.separator())
        submenu.addItem(NSMenuItem.sectionHeader(title: "Supported apps"))
        // A view, not menu items: it has no hover highlight and cannot be mistaken for a choice.
        let caption = NSTextField(labelWithString: "ChatGPT · Codex · VS Code · Claude · Gemini")
        caption.font = .systemFont(ofSize: 11)
        caption.setAccessibilityLabel("Supported apps: ChatGPT, Codex, VS Code, Claude, Gemini")
        let width = ceil(caption.intrinsicContentSize.width)
        let height = ceil(caption.intrinsicContentSize.height)
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: width + 28, height: height + 8))
        caption.frame = NSRect(x: 14, y: 2, width: width, height: height)
        holder.addSubview(caption)
        let note = NSMenuItem()
        note.view = holder
        submenu.addItem(note)
        enterCaption = caption
        enterParent.submenu = submenu
        keys.onTyping = { [weak self] event, code, pid in
            self?.typeIntoDraft(event, code: code, pid: pid) ?? false
        }
        keys.onAction = { [weak self] action, pid, chromeField in
            guard let self, let active = self.streamInUse else { return }
            if action == .escape {
                // Invalidate delivery before the next queued decoder callback.
                self.cancelPending()
            }
            // Keep slow Accessibility queries and audio teardown out of the key tap.
            Task { @MainActor in
                guard self.streamInUse === active else { return }
                self.handleKey(action, pid: pid, chromeField: chromeField)
            }
        }
        keys.onDisabled = { [weak self] in
            guard let self, let active = self.streamInUse else { return }
            self.enterRequest.cancel()
            self.problem = Diagnostic.keyLost.rawValue
            Task { @MainActor in
                guard self.streamInUse === active, self.live else { return }
                self.stop()
            }
        }
    }

    private func rebuildShortcuts() {
        shortcutMenu.removeAllItems()
        for key in Shortcut.allCases {
            let item = shortcutMenu.addItem(withTitle: key.title, action: #selector(toggleShortcut(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key.rawValue
            item.state = shortcuts.contains(key) ? .on : .off
        }
        shortcutMenu.addItem(.separator())
        let item = shortcutMenu.addItem(withTitle: "Tap to insert, double-tap to stop",
                                        action: #selector(toggleTapMode), keyEquivalent: "")
        item.target = self
        item.state = insertOnTap ? .on : .off
    }

    @objc private func toggleShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let key = Shortcut(rawValue: raw) else { return }
        if shortcuts.contains(key) {
            guard shortcuts.count > 1 else { return }
            shortcuts.remove(key)
        } else { shortcuts.insert(key) }
        tracker = ShortcutTracker()
        Shortcut.save(shortcuts)
        rebuildShortcuts()
    }

    @objc private func toggleTapMode() {
        insertOnTap.toggle()
        tracker = ShortcutTracker()
        UserDefaults.standard.set(insertOnTap, forKey: "InsertOnTap")
        rebuildShortcuts()
    }

    @objc private func toggleEnter() {
        guard !busy || live else { NSSound.beep(); return }
        if !enterSends {
            let alert = NSAlert()
            alert.messageText = "Send with Return while dictating?"
            alert.informativeText = "In ChatGPT, Codex, VS Code, Claude and Gemini, Return can submit the entire draft or run a command in a terminal, even without dictation. Shift-Return keeps its normal behavior."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Enable")
            guard present(alert) == .alertSecondButtonReturn, !busy || live else { return }
            if live && !keys.running { NSSound.beep(); return }
        }
        enterSends.toggle()
        UserDefaults.standard.set(enterSends, forKey: "SendVerifiedReturn")
        keys.interceptsReturn = live && enterSends
        refresh()
    }

    private func observe(_ event: NSEvent) {
        guard event.type == .flagsChanged else {
            // Our own paste can arrive between two taps or while finishing.
            if event.type == .keyDown, event.keyCode == 9, event.modifierFlags.contains(.command),
               event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return }
            tracker.cancel()
            if preview.panel.isVisible, !keys.running, event.type == .keyDown, event.keyCode == 53,
               event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                closePreview()
            }
            return
        }
        switch tracker.flagsChanged(code: event.keyCode, flags: event.modifierFlags, time: event.timestamp,
                                    enabled: shortcuts, live: live, insertOnTap: insertOnTap) {
        case .toggle: toggle()
        case .insert:
            commitPhrase()
        case nil: break
        }
    }

    private func handleKey(_ action: ListeningAction, pid: pid_t?, chromeField: AXUIElement?) {
        if action == .escape { stop(); return }
        guard streamInUse != nil, !session.closed else { return }
        guard live, enterSends else { return }
        guard let pid else { return }
        debugLog.record(inSpeech || finishing > 0 ? .returnDuringSpeech :
            (lastInsertion == nil ? .returnBeforeInsertion : .returnAfterInsertion))
        returnField = chromeField ?? Destination.frontFocusedElement()
        enterRequest.request(pid)
        stop()
    }

    private func cancelReturn() {
        returnField = nil
        if enterRequest.pending || returnTask != nil { debugLog.record(.requestCancelled) }
        enterRequest.cancel()
        returnTask?.cancel()
        returnTask = nil
    }

    private func sendReturnIfRequested() {
        defer { returnField = nil }
        guard let pid = enterRequest.target else { return }
        enterRequest.cancel()
        let verdict = ReturnGate.check(hasProblem: problem != nil, hasUnsent: !recovery.isEmpty,
                                       closed: session.closed, quitting: quitPending,
                                       targetIsFront: NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)
        guard verdict == .send else {
            if verdict == .blockedByUnsent { problem = Diagnostic.draftBlocked.rawValue }
            return
        }
        // Dictation follows focus during decoding. A request to send must not.
        if let lastInsertion, returnField.map({ !CFEqual(lastInsertion.element, $0) }) ?? true {
            problem = Diagnostic.fieldChanged.rawValue
            return
        }
        let field = lastPhrase.isEmpty ? nil : lastInsertion
        let chrome = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.google.Chrome"
        if chrome && field == nil {
            problem = Diagnostic.textMismatch.rawValue
            return
        }
        let expected = lastPhrase
        let before = valueBefore
        returnTask = Task {
            defer {
                if !Task.isCancelled {
                    returnTask = nil
                    clearEvidence()
                    refresh()
                }
            }
            // Wait until the field shows the inserted text. An app that doesn't report its
            // contents gets a short fixed pause instead.
            var plan = ReturnPlan.sendAfterPause
            if let field {
                let deadline = Date().addingTimeInterval(2)
                // Once the field has shown the text, a hand edit of it can't un-confirm it.
                @MainActor func shows() -> Bool? {
                    if chrome {
                        return Destination.confirmsGeminiPhrase(expected, before: before, after: field.draft)
                    }
                    guard !insertionSeen else { return field.hasValue ? true : nil }
                    let result = field.confirms(expected, before: before)
                    if result == true { insertionSeen = true }
                    return result
                }
                while shows() == false, Date() < deadline, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                plan = ReturnPlan.after(shows: shows())
            }
            if plan == .sendAfterPause { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled, !live, !session.closed, !quitPending else { return }
            guard plan != .skip else {
                problem = Diagnostic.textMismatch.rawValue
                return
            }
            if let field, Destination.frontFocusedElement().map({ !CFEqual(field.element, $0) }) ?? true {
                problem = Diagnostic.fieldChanged.rawValue
                return
            }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                problem = Diagnostic.appChanged.rawValue
                return
            }
            if chrome, let field, Destination.geminiEditor(pid: pid).map({ CFEqual(field.element, $0) }) != true {
                problem = Diagnostic.fieldChanged.rawValue
                return
            }
            guard CGPreflightPostEventAccess(), !IsSecureEventInputEnabled() else {
                problem = Diagnostic.permissionDenied.rawValue
                return
            }
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false) else {
                problem = Diagnostic.eventUnavailable.rawValue
                return
            }
            if plan == .sendNow { debugLog.record(.verifiedViaValue) }
            cues.play(.send)
            down.postToPid(pid)
            up.postToPid(pid)
            debugLog.record(.returnPosted)
        }
    }

    @objc private func permissions() {
        checkAccess("TextEdit", identifier: "com.apple.TextEdit")
    }

    @objc private func chatGPTAccess() {
        let url = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        checkAccess("ChatGPT", identifier: Bundle(url: url)?.bundleIdentifier ?? "com.openai.chat")
    }

    private func checkAccess(_ name: String, identifier: String) {
        let allowed = Destination.hasAccess(to: identifier)
        installMonitors()
        let alert = NSAlert()
        alert.alertStyle = allowed ? .informational : .warning
        alert.messageText = allowed ? "\(name) access is enabled" : "This build can’t access \(name)"
        alert.informativeText = allowed
            ? "Click in an editable field in \(name) and choose Start dictation from the InkVoice menu."
            : """
            If System Settings already shows access, it may apply to an older build. Use Show InkVoice in Finder to locate this copy.

            In Privacy & Security → System & App Protection Override, select this copy of InkVoice and allow \(name). Choose At Any Time for ongoing access. For Ask First, request temporary access below.
            """
        alert.addButton(withTitle: "OK")
        if !allowed {
            alert.addButton(withTitle: "Show InkVoice in Finder")
            alert.addButton(withTitle: "Request Temporary Access")
        }
        switch present(alert) {
        case .alertSecondButtonReturn:
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        case .alertThirdButtonReturn:
            _ = Destination.hasAccess(to: identifier, prompt: true)
        default: break
        }
    }

    @objc private func toggle() {
        if live { stop(); return }
        guard !busy else { refresh(); return }
        debugLog.record(.startRequested)
        session.begin()
        lastReading.removeAll()
        tracker = ShortcutTracker()
        firstInsertion = true
        cancelReturn()
        clearEvidence()
        lastInsertion = nil
        clearDrafts()
        problem = nil
        refresh()
        Task { await run(demo: false) }
    }

    @objc private func copyLast() {
        guard !lastText.isEmpty else { return }
        if !writeClipboard(lastText) { debugLog.recordIssue(.copy); NSSound.beep() }
    }

    @objc private func copyVisible() {
        guard !preview.content.string.isEmpty else { return }
        if problem != nil || session.paused { copyPending(); return }
        if !writeClipboard(preview.content.string) {
            debugLog.recordIssue(.copy)
            preview.label.stringValue = Diagnostic.copy.rawValue
        }
    }

    private func writeClipboard(_ text: String) -> Bool {
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        return board.setString(text, forType: .string)
    }

    @objc private func copyPending() {
        guard !recovery.isEmpty else { return }
        let copied = session.copy(using: writeClipboard)
        if copied { hideWarning() }
        else {
            session.retain("")
            stop()
            problem = Diagnostic.copyPending.rawValue
            refresh()
        }
    }

    private func clearEvidence() {
        insertionWatcher?.cancel()
        insertionWatcher = nil
        insertionSeen = false
        valueBefore = nil
        lastPhrase = ""
    }

    private func watchInsertion(_ destination: Destination) {
        insertionWatcher = Task { [weak self] in
            let deadline = Date().addingTimeInterval(2)
            while Date() < deadline {
                guard !Task.isCancelled, let self else { return }
                if destination.confirms(self.lastPhrase, before: self.valueBefore) == true {
                    self.insertionSeen = true
                    return
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
    }

    private func cancelPending() {
        cancelReturn()
        clearEvidence()
        session.close()
        lastReading.removeAll()
        queue.removeAll()
        finishing = 0
        clearDrafts()
        lastPhrase = ""
        lastInsertion = nil
        target = nil
        problem = nil
    }

    @objc private func closePreview() {
        cancelPending()
        stop()
    }

    private func hideWarning() {
        problem = nil
        refresh()
    }

    @objc private func discard() {
        guard !busy else { return }
        session.discard()
        hideWarning()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func stop() {
        session.stop()
        keys.stop()
        mic.stop()
        refresh()
    }

    private func observeInterruptions() {
        let cancel: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.busy || self.session.paused || self.returnTask != nil else { return }
                self.cancelReturn()
                self.clearEvidence()
                self.session.interrupt()
                self.stop()
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main, using: cancel)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: cancel)
    }

    // Audio-based silence timers cannot detect a stalled input device.
    private func watchMicrophone() -> Task<Void, Never> {
        lastAudio = .now
        return Task {
            while live {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if live && lastAudio.duration(to: .now) >= .seconds(5) {
                    problem = Diagnostic.stalled.rawValue
                    session.retain("")
                    stop()
                }
            }
        }
    }

    private func updateWatcher() {
        guard session.paused, !quitPending else {
            watcher?.cancel()
            watcher = nil
            return
        }
        guard watcher == nil else { return }
        watcher = Task {
            while session.paused {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                guard !Task.isCancelled else { return }
                resumeIfBack()
            }
        }
    }

    private func resumeIfBack() {
        var gate = SessionGate()
        gate.paused = session.paused
        gate.live = live
        gate.busy = busy
        gate.closed = session.closed || quitPending
        gate.decoding = decoding
        gate.queued = !queue.isEmpty
        gate.pendingResults = finishing
        gate.hasUnsent = !recovery.isEmpty
        gate.hasHeldField = session.paused
        gate.hasLastField = session.paused
        guard gate.mayResumePaused || gate.mayInsertHeldAfterEnd else { return }
        var reason: String?
        guard let field = Destination.focused(failure: &reason),
              live || (field.hasReportedRange && field.state.selectedLength == 0),
              let text = session.takeHeld(focused: field.field, working: inSpeech) else { return }
        decoding = true
        refresh()
        debugLog.record(.focusRestored)
        Task {
            if !session.closed { await deliver(text, to: field) }
            else { session.retain(text) }
            await drain(demo: false)
        }
    }

    private func finishQuitIfReady() {
        if quitPending && !busy {
            quitPending = false
            NSApp.terminate(nil)
        }
    }

    private func refresh() {
        startItem.title = live ? "Stop dictation" : (busy ? "Processing…" : "Start dictation")
        debugItem.state = debugLog.enabled ? .on : .off
        updateIndicators()
        updateRecordingIcon()
        discardItem.isHidden = busy || (problem == nil && recovery.isEmpty)
        copyItem.isHidden = recovery.isEmpty
        copyLastItem.isHidden = lastText.isEmpty
        enterParent.state = enterSends ? .on : .off
        enterItem.title = enterSends ? "Turn off" : "Turn on"
        enterCaption?.textColor = enterSends ? .secondaryLabelColor : .tertiaryLabelColor
        if !busy && !session.paused { lastInsertion = nil }
        updateWatcher()
        if session.closed {
            preview.content.string = ""
            preview.panel.orderOut(nil)
        } else if let problem {
            preview.show(problem, recovery.text, error: true)
        } else if session.paused {
            preview.show(live ? "Listening • Focus a text field to insert" :
                "Unsent • Return to last field or copy", recovery.text, error: true, canInsert: live)
        } else if enterRequest.pending || returnTask != nil {
            preview.show("Sending…", sending: true)
        } else if session.phase == .preparing {
            preview.show("Preparing local speech model…")
        } else if busy {
            let view = drafts.visible?.phrase.display
            let partial = view?.text ?? ""
            let feedback = PreviewFeedback(live: live, inSpeech: inSpeech,
                hearingSpeech: streamInUse?.hearingSpeech == true,
                finalizing: finishing > 0 || drafts.finalizing,
                hasText: !partial.isEmpty, keysUnavailable: keysUnavailable)
            preview.show(feedback.status, partial, canInsert: live, typed: view?.ranges ?? [],
                         activity: feedback.microphone)
        } else { preview.panel.orderOut(nil) }
    }

    private func run(demo: Bool) async {
        defer {
            keys.stop()
            streamInUse = nil
            clearDrafts()
            keysUnavailable = false
            inSpeech = false
            target = nil
            session.finish()
            sendReturnIfRequested()
            if returnTask == nil { clearEvidence() }
            refresh()
            finishQuitIfReady()
        }
        let root = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/models")
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["PauseSeconds": 2.0, "TimeoutSeconds": 60.0])
        let pause = min(5, max(0.5, defaults.double(forKey: "PauseSeconds")))
        typingPause = pause
        let timeout = min(600, max(5, defaults.double(forKey: "TimeoutSeconds")))
        do {
            try await decoder.load(root.appendingPathComponent("ggml-parakeet-tdt-0.6b-v2-q8_0.bin"))
            guard !session.closed else { return }
            debugLog.record(.modelReady)
            let stream = try Stream(vad: root.appendingPathComponent("ggml-silero-v6.2.0.bin"),
                                    pause: pause, timeout: timeout)
            if demo {
                try await simulate(stream)
            } else {
                if monitors.isEmpty { installMonitors() }
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    problem = Diagnostic.microphone.rawValue
                    return
                }
                guard !session.closed else { return }
                await Destination.prepareEditor()
                guard !session.closed, !quitPending else { return }
                keys.interceptsReturn = enterSends
                keysUnavailable = !keys.start()
                let frames = try mic.start()
                streamInUse = stream
                session.listen()
                debugLog.record(.listening)
                cues.play(.start)
                let watchdog = watchMicrophone()
                defer { watchdog.cancel() }
                refresh()
                var firstAudio = true
                for await chunk in frames {
                    lastAudio = .now
                    if firstAudio {
                        debugLog.record(.firstAudio)
                        firstAudio = false
                    }
                    process(try stream.feed(cues.filter(mic.convert(chunk))), demo: false)
                }
                process(try stream.feed(cues.filter(mic.finishConversion())), demo: false)
            }
            process(try stream.finish(), demo: demo)
            if !demo && mic.inputFailed && problem == nil {
                session.retain("")
                problem = Diagnostic.inputChanged.rawValue
                stop()
            }
        } catch {
            session.retain("")
            problem = Diagnostic.engine.rawValue
            stop()
        }
        sealDraft(demo: demo)
        while decoding { try? await Task.sleep(for: .milliseconds(20)) }
        if demo {
            print("Demo segments:", recovery.segments.count, "Accessibility enabled:", AXIsProcessTrusted())
            session.finish()
            session.discard()
            NSApp.terminate(nil)
        }
    }

    private func clearDrafts() {
        typingTimer?.cancel()
        typingTimer = nil
        drafts = Drafts()
    }

    private func typeIntoDraft(_ event: CGEvent, code: Int64, pid: pid_t) -> Bool {
        guard live, !session.closed, !session.paused, problem == nil, let streamInUse,
              let visible = drafts.visible, let field = visible.field, field.pid == pid,
              !IsSecureEventInputEnabled() else { return false }
        // Keep disk writes out of the key tap. Log only the route of a pending paste.
        func report(_ route: DebugLog.Event) {
            guard debugLog.enabled else { return }
            let now = Date.now
            Task { @MainActor [weak self] in self?.debugLog.record(route, now: now) }
        }
        if code == 9, event.flags.contains(.maskCommand), !ListeningKeys.isPlainPaste(event, code: code) {
            report(.inlinePasteModified)
            return false
        }
        guard let draft = drafts.current else {
            if ListeningKeys.isPlainPaste(event, code: code) { report(.inlinePasteAfterSeal) }
            return false
        }
        guard field.acceptsTyping() else {
            if ListeningKeys.isPlainPaste(event, code: code) { report(.inlinePasteFieldSkipped) }
            return false
        }
        guard let input = ListeningKeys.literal(event, code: code, paste: { ListeningKeys.readPaste(report: report) }),
              draft.phrase.edit(input) else { return false }
        tracker.cancel()
        typingTimer?.cancel()
        typingTimer = Task { [weak self] in
            guard let self else { return }
            do { try await Task.sleep(for: .seconds(self.typingPause)) } catch { return }
            self.sealDraft()
        }
        // Split the audio here, keeping the final reading before this typed suffix.
        let events = streamInUse.commit()
        streamInUse.typed()
        Task { @MainActor [weak self] in self?.refresh() }
        process(events, demo: false, redraw: false)
        return true
    }

    // A flush marker shares the decoder queue so it cannot overtake a final reading.
    private func sealDraft(demo: Bool = false) {
        guard let draft = drafts.current else { return }
        typingTimer?.cancel()
        typingTimer = nil
        drafts.seal()
        queue.append(Job(id: segment, pcm: [], final: true, group: draft, flush: true, failure: nil))
        startDrain(demo: demo)
    }

    private func startDrain(demo: Bool) {
        if !queue.isEmpty && !decoding {
            decoding = true
            Task { await drain(demo: demo) }
        }
    }

    private func process(_ events: [Session.Event], demo: Bool, redraw: Bool = true) {
        guard !session.cancelled else { return }
        // The detector can change between previews. Update only the icon on those frames.
        if events.isEmpty {
            if redraw, live, inSpeech, problem == nil, !session.paused, !enterRequest.pending {
                preview.setActivity(streamInUse?.hearingSpeech == true ? .speech : .listening)
            }
            return
        }
        for event in events {
            switch event {
            case .began:
                inSpeech = true
                segment += 1
                debugLog.record(.speechDetected, segment: segment)
                if live, problem == nil, !session.paused, !enterRequest.pending {
                    preview.setActivity(.speech)
                }
                failureReason = nil
                target = demo ? nil : Destination.focused(failure: &failureReason)?.field
                debugLog.record(.focusChecked, segment: segment)
                if typingTimer == nil || drafts.current?.field != target { sealDraft(demo: demo) }
                typingTimer?.cancel()
                typingTimer = nil
                if drafts.current == nil { drafts.current = Draft(target) }
                drafts.current?.phrase.begin(segment)
            case .preview(let pcm), .finalize(let pcm):
                guard let draft = drafts.current else { continue }
                let final: Bool
                if case .finalize = event { final = true } else { final = false }
                debugLog.record(final ? .finalQueued : .previewQueued, segment: segment)
                queue.removeAll { !$0.final }
                queue.append(Job(id: segment, pcm: pcm, final: final, group: draft, flush: false, failure: failureReason))
                if final {
                    inSpeech = false
                    finishing += 1
                    target = nil
                }
            case .ended: stop()
            }
        }
        if redraw { refresh() }
        startDrain(demo: demo)
    }

    private func drain(demo: Bool) async {
        defer { decoding = false; refresh(); finishQuitIfReady() }
        while !queue.isEmpty {
            let job = queue.removeFirst()
            let group = job.group
            if job.flush {
                await flush(group, demo: demo, failure: job.failure)
                refresh()
                continue
            }
            debugLog.record(job.final ? .finalStarted : .previewStarted, segment: job.id)
            var decoded = try? await decoder.decode(job.pcm)
            guard !session.cancelled else { return }
            if let raw = decoded, ScriptGuard.hasForeignScript(raw) {
                decoded = ScriptGuard.repair(raw, previous: lastReading[job.id] ?? "")
            }
            if !job.final, let decoded, !decoded.isEmpty { lastReading[job.id] = decoded }
            let text = demo ? decoded : decoded.map { dictionary.apply(to: $0) }
            if job.final {
                debugLog.record(.finalDecoded, segment: job.id)
                finishing -= 1
                let preview = lastReading.removeValue(forKey: job.id) ?? ""
                switch FinalReading(text, preview: preview) {
                case .phrase(let text): group.phrase.update(job.id, speech: text)
                case .noise: debugLog.record(.recognitionEmpty)
                case .failure(let preview):
                    group.failed = true
                    group.phrase.update(job.id, speech: demo ? preview : dictionary.apply(to: preview))
                }
                if drafts.current === group, group.phrase.latest == job.id, typingTimer == nil {
                    drafts.seal()
                    await flush(group, demo: demo, failure: job.failure)
                }
            } else if let text, !text.isEmpty {
                group.phrase.update(job.id, speech: text)
                debugLog.record(.firstPreview, segment: job.id)
            }
            refresh()
        }
    }

    private func flush(_ group: Draft, demo: Bool, failure: String?) async {
        defer { drafts.delivered(group) }
        guard !session.cancelled else { return }
        let text = group.phrase.display.text
        if group.failed { recover(text, reason: Diagnostic.recognition.rawValue); return }
        guard !text.isEmpty else { return }
        if demo || session.closed { session.retain(text); return }
        // A short phrase may have no intermediate preview. Show the final reading during delivery.
        if drafts.visible === group { refresh() }
        var reason: String?
        let focus = Destination.focused(failure: &reason)
        if group.phrase.mixed && focus?.field != group.field {
            recover(text, reason: Diagnostic.changed.rawValue)
            return
        }
        switch Destination.delivery(text, onset: group.field, focused: focus, session: &session) {
        case .insert(let phrase, let destination): await deliver(phrase, to: destination)
        case .hold: debugLog.record(.holdingForFocus)
        case .recover: recover(text, reason: reason ?? failure ?? Diagnostic.manual.rawValue)
        }
    }

    private func deliver(_ text: String, to origin: Destination) async {
        let continuing = lastInsertion?.field == origin.field &&
            (!origin.hasReportedRange || lastInsertion?.state == origin.state)
        let track = streamInUse != nil && NSRunningApplication(processIdentifier: origin.pid)?.bundleIdentifier
            .map { identifier in
                ListeningAction.apps.contains(identifier) ||
                    (identifier == "com.google.Chrome" && enterSends &&
                     Destination.geminiEditor(pid: origin.pid).map { CFEqual($0, origin.element) } == true)
            } == true
        let outcome = await origin.insert(text, continuing: continuing, previous: String(lastText.suffix(48)),
                                          matchCase: UserDefaults.standard.bool(forKey: Self.matchCaseKey),
                                          keepsCapital: dictionary.keepsCapital) { [weak self] event in
            self?.debugLog.record(event)
        }
        guard !session.cancelled else { return }
        switch outcome {
        case .failed(let reason):
            debugLog.record(.insertionFailed)
            recover(text, reason: reason)
        case .inserted(let spaced, let before):
            debugLog.record(.inserted)
            lastText = firstInsertion ? text : lastText + " " + text
            firstInsertion = false
            if !inSpeech && !enterRequest.pending { cues.play(.insert) }
            clearEvidence()
            if track {
                lastPhrase = spaced
                valueBefore = before
                if NSRunningApplication(processIdentifier: origin.pid)?.bundleIdentifier != "com.google.Chrome" {
                    watchInsertion(origin)
                }
            }
            lastInsertion = origin
            // An unreadable field never reports the moved caret, so keep its state to space the next phrase.
            if !origin.isUnreadable { lastInsertion?.follow(spaced, insertedAt: origin) }
        }
    }

    private func recover(_ text: String, reason: String) {
        session.retain(text)
        if !session.closed {
            problem = problem ?? reason
            stop()
        }
    }

    private func simulate(_ stream: LocalSpeech.Stream) async throws {
        guard let path = CommandLine.arguments.last, path.hasSuffix(".wav") else { throw SpeechFailure.invalidAudio }
        let clip = URL(fileURLWithPath: path)
        let file = try AVAudioFile(forReading: clip)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))
        else { throw SpeechFailure.invalidAudio }
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        for start in stride(from: 0, to: samples.count, by: 1600) {
            process(try stream.feed(Array(samples[start..<min(start + 1600, samples.count)])), demo: true)
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}

#if INKVOICE_UPDATES
extension App: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard updateSafe else {
            throw NSError(domain: "InkVoice", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Finish dictation and save unsent text before updating."
            ])
        }
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        updateSafe
    }
}
#endif
