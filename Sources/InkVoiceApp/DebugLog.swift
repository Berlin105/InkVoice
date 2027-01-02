import Foundation

/// Only fixed events can enter the log. No editor, audio or transcript data.
struct DebugLog {
    enum Event: String {
        case enabled, disabled, expired, listening, inserted, insertionFailed
        case returnDuringSpeech, returnAfterInsertion, returnBeforeInsertion
        case requestCancelled, verifiedViaValue, returnPosted
        case directWrite, pasteStarted, pastePosted, pasteConfirmed, pasteAssumed, pasteUnconfirmed
        case clipboardRestored, clipboardRestoreSkipped, clipboardRestoreFailed
        case holdingForFocus, focusRestored, recognitionEmpty
        case startRequested, modelReady, firstAudio
        case inlinePasteText, inlinePasteTextPackage, inlinePasteNative, inlinePasteUnavailable
        case inlinePasteChanged, inlinePasteFieldSkipped, inlinePasteAfterSeal, inlinePasteModified
    }

    enum Recognition: String {
        case speechDetected, focusChecked, previewQueued, previewStarted, firstPreview
        case finalQueued, finalStarted, finalDecoded
    }

    // Keep only the first occurrence of each milestone per segment.
    private var lastSegment = [Recognition: Int]()

    mutating func record(_ milestone: Recognition, segment: Int, now: Date = .now) {
        guard enabled, lastSegment[milestone] != segment else { return }
        lastSegment[milestone] = segment
        append("\(milestone.rawValue) segment=\(segment)", now: now)
    }

    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/InkVoice/debug.log")
    }

    private let fileURL: URL?
    private(set) var writeFailed = false

    init(fileURL: URL? = nil) { self.fileURL = fileURL }

    mutating func maintain(now: Date = .now) {
        if enabled, let start, now.timeIntervalSince(start) >= 5 * 3600 {
            record(.expired, now: now)
        }
        guard !enabled, let fileURL,
              let modified = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              now.timeIntervalSince(modified) >= 24 * 3600 else { return }
        do { try FileManager.default.removeItem(at: fileURL) }
        catch { writeFailed = true }
    }

    private var start: Date?
    private(set) var lines = [String]()
    var enabled: Bool { start != nil }

    mutating func toggle(now: Date = .now) {
        if enabled {
            record(.disabled, now: now)
            start = nil
        } else {
            start = now
            writeFailed = false
            if let fileURL {
                do {
                    try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                            withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        try FileManager.default.removeItem(at: fileURL)
                    }
                    writeFailed = !FileManager.default.createFile(atPath: fileURL.path, contents: nil,
                                                                    attributes: [.posixPermissions: 0o600])
                } catch { writeFailed = true }
            }
            lines.removeAll()
            lastSegment.removeAll()
            record(.enabled, now: now)
        }
    }

    mutating func record(_ event: Event, now: Date = .now) {
        append(event.rawValue, now: now)
    }

    mutating func recordIssue(_ issue: Diagnostic) {
        append(issue.rawValue, now: .now)
    }

    mutating func recordLengthMismatch(expected: Int?, reported: Int?) {
        let expected = expected.map(String.init) ?? "unavailable"
        let reported = reported.map(String.init) ?? "unavailable"
        append("R13 UTF-16 length expected=\(expected) reported=\(reported)", now: .now)
    }

    private mutating func append(_ label: String, now: Date) {
        guard let start else { return }
        let seconds = max(0, now.timeIntervalSince(start))
        let expired = seconds >= 5 * 3600
        if expired { self.start = nil }
        let line = String(format: "%.3f s  ", seconds) + (expired ? Event.expired.rawValue : label)
        lines.append(line)
        if let fileURL, !writeFailed {
            do {
                let handle = try FileHandle(forUpdating: fileURL)
                defer { try? handle.close() }
                let entry = Data((now.ISO8601Format() + "  " + line + "\n").utf8)
                if try handle.seekToEnd() + UInt64(entry.count) > 256_000 {
                    try handle.seek(toOffset: 128_000)
                    let tail = try handle.readToEnd() ?? Data()
                    try handle.truncate(atOffset: 0)
                    try handle.seek(toOffset: 0)
                    if let newline = tail.firstIndex(of: 10) {
                        try handle.write(contentsOf: tail.suffix(from: tail.index(after: newline)))
                    }
                }
                try handle.write(contentsOf: entry)
            } catch { writeFailed = true }
        }
        if lines.count > 200 { lines.removeFirst() }
    }
}

/// Stable identifiers for the preview and the local diagnostics viewer.
enum Diagnostic: String, CaseIterable {
    case draftBlocked = "R01 Return blocked • Check field or unsent text"
    case sessionBlocked = "R02 Return blocked • Session changed"
    case noInsertion = "R03 Return blocked • No inserted phrase"
    case appChanged = "R04 Return blocked • App changed"
    case permissionDenied = "R05 Return blocked • Check permissions"
    case fieldChanged = "R06 Return blocked • Field changed"
    case cursorChanged = "R07 Return blocked • Cursor moved"
    case rangeUnavailable = "R08 Return blocked • Cannot read draft"
    case textMismatch = "R09 Return blocked • Text mismatch"
    case eventUnavailable = "R10 Return blocked • Key unavailable"
    case lateChange = "R11 Return blocked • Focus or draft changed"
    case selectionChanged = "R12 Return blocked • Text selected"
    case lengthChanged = "R13 Return blocked • Length changed"
    case heldKey = "R14 Return held too long • Check the draft"
    case noField = "I01 Unsent text • No compatible text field"
    case access = "I02 Unsent • Check app access"
    case cursor = "I03 Unsent text • Can't verify the cursor"
    case selection = "I04 Unsent text • Can't verify selection"
    case unsupported = "I05 Unsent text • Field doesn't support insertion"
    case changed = "I06 Unsent text • Field or selection changed"
    case rejected = "I07 Unsent text • Editor rejected insertion"
    case pastePermission = "I08 Unsent text • Paste permission needed"
    case clipboard = "I09 Unsent text • Clipboard unavailable"
    case restore = "I10 Check paste • Clipboard restore failed"
    case unconfirmed = "I11 Check the editor • Paste unconfirmed"
    case missing = "I12 Unsent text • Missing destination"
    case lost = "I13 Unsent text • Selection lost focus"
    case manual = "I14 Unsent text • Paste manually"
    case copy = "I15 Copy failed. Try again."
    case copyPending = "I16 Copy failed. Your text is still here."
    case stalled = "A01 Audio input stopped. Check the microphone."
    case microphone = "A02 Allow microphone access in System Settings."
    case inputChanged = "A03 Audio input changed. Check the microphone and restart dictation."
    case engine = "A04 Check model files and audio input. Dictation stopped."
    case recognition = "A05 Recognition failed. Check any remaining preview."
    case keyLost = "K01 Key controls unavailable • Check the draft"
    case keyStart = "K02 Key controls unavailable • Turn off Enter sends"
}
