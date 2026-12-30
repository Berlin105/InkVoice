import AppKit
import InkVoiceCore

/// A dictionary selection is local to this installation. Only explicit edits write data.
@MainActor
final class PersonalDictionary {
    private static let fileName = "custom-vocabulary.json"
    private static let maxBytes = 4 * 1024 * 1024
    private static let folderKey = "dictionaryFolder"
    private let defaults: UserDefaults
    private let defaultFolder: URL
    private(set) var file: URL
    private var vocabulary = Vocabulary([])
    private(set) var entries = [VocabularyEntry]()
    private(set) var problem: String?
    private var loaded: Data?

    init(defaultFolder: URL = FileManager.default.urls(for: .applicationSupportDirectory,
                                                       in: .userDomainMask)[0].appendingPathComponent("InkVoice"),
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.defaultFolder = defaultFolder
        let folder = defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        file = (folder ?? defaultFolder).appendingPathComponent(Self.fileName)
        reloadIfChanged()
    }

    /// Whether a phrase starting with this word should keep its capital in mid-sentence:
    /// a dictionary term, or a word macOS only recognizes with its capital, such as a name.
    func keepsCapital(_ word: String) -> Bool {
        if entries.contains(where: { $0.term.split(separator: " ").first.map(String.init) == word }) { return true }
        let lower = word.lowercased()
        let checker = NSSpellChecker.shared
        return !checker.hasLearnedWord(lower) && checker.checkSpelling(
            of: lower, startingAt: 0, language: "en", wrap: false,
            inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound
    }

    var usesCustomLocation: Bool { defaults.string(forKey: Self.folderKey) != nil }

    private func read(_ url: URL, custom: Bool) throws -> Data? {
        let manager = FileManager.default
        if custom {
            let folder = url.deletingLastPathComponent()
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
            else { throw CocoaError(.fileNoSuchFile) }
        }
        let attributes: [FileAttributeKey: Any]
        do { attributes = try manager.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.intValue <= Self.maxBytes
        else { throw CocoaError(.fileReadCorruptFile) }
        return try Data(contentsOf: url)
    }

    func apply(to text: String) -> String {
        reloadIfChanged()
        return vocabulary.apply(to: text)
    }

    func reloadIfChanged() {
        do {
            let data = try read(file, custom: usesCustomLocation)
            if data != loaded {
                let fresh = try data.map(Vocabulary.entries(fromJSON:)) ?? []
                set(fresh, data: data)
            }
            problem = nil
        } catch {
            problem = "Can’t read dictionary. Keeping the last valid entries."
        }
    }

    var status: String {
        if let problem { return problem }
        let count = entries.count
        let conflicts = vocabulary.conflicts.map(\.phrase)
        if !conflicts.isEmpty {
            return "\(count) entries • ignored, claimed twice: \(conflicts.joined(separator: ", "))"
        }
        return count == 0 ? "No words yet" : (count == 1 ? "1 entry" : "\(count) entries")
    }

    private func set(_ entries: [VocabularyEntry], data: Data?) {
        self.entries = entries
        loaded = data
        vocabulary = Vocabulary(entries)
        problem = nil
    }

    private func prepareDefaultFolder() throws {
        try FileManager.default.createDirectory(at: defaultFolder, withIntermediateDirectories: true)
    }

    func save(_ updated: [VocabularyEntry]) throws {
        let data = Vocabulary.json(for: updated)
        guard data.count <= Self.maxBytes,
              try Vocabulary.entries(fromJSON: data).count == updated.count,
              problem == nil, try read(file, custom: usesCustomLocation) == loaded
        else { throw CocoaError(.fileWriteUnknown) }
        if !usesCustomLocation { try prepareDefaultFolder() }
        try data.write(to: file, options: loaded == nil ? .withoutOverwriting : .atomic)
        set(updated, data: data)
    }

    /// Prefer an existing destination, even if the current folder is offline.
    /// Replace only on explicit request. Keep the original.
    func select(folder: URL?, replaceExisting: Bool = false) throws {
        reloadIfChanged()
        let destination = folder ?? defaultFolder
        let custom = destination.standardizedFileURL.path != defaultFolder.standardizedFileURL.path
        let target = destination.appendingPathComponent(Self.fileName)
        var data = try read(target, custom: custom)
        if replaceExisting {
            guard problem == nil, let current = loaded, data != nil,
                  try read(target, custom: custom) == data else { throw CocoaError(.fileWriteUnknown) }
            try current.write(to: target, options: .atomic)
            data = current
        } else if data == nil, let current = loaded {
            guard problem == nil else { throw CocoaError(.fileReadUnknown) }
            if !custom { try prepareDefaultFolder() }
            try current.write(to: target, options: .withoutOverwriting)
            data = current
        }
        let fresh = try data.map(Vocabulary.entries(fromJSON:)) ?? []
        if custom { defaults.set(destination.path, forKey: Self.folderKey) }
        else { defaults.removeObject(forKey: Self.folderKey) }
        file = target
        set(fresh, data: data)
    }

    func edit() {
        reloadIfChanged()
        let type = try? FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType
        if let type, type != .typeRegular {
            notify("Choose a folder containing a regular dictionary file.")
            return
        }
        if type == nil {
            do { try save([]) }
            catch { notify("The dictionary could not be created. Check its location."); return }
        }
        let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
        if let editor {
            NSWorkspace.shared.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(file)
        }
    }

    func chooseLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Use the dictionary in this folder, or copy yours here if absent. A synced folder may share your words."
        panel.prompt = "Use This Folder"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        relocate(to: folder)
    }

    func useDefaultLocation() { relocate(to: nil) }

    private func relocate(to folder: URL?) {
        do {
            reloadIfChanged()
            let target = (folder ?? defaultFolder).appendingPathComponent(Self.fileName)
            guard target.resolvingSymlinksInPath() != file.resolvingSymlinksInPath() else { return }
            let custom = target.deletingLastPathComponent().standardizedFileURL.path != defaultFolder.standardizedFileURL.path
            var replace = false
            if problem == nil, let source = loaded, let existing = try read(target, custom: custom) {
                let alert = NSAlert()
                alert.messageText = "That location already has a dictionary"
                alert.informativeText = "Use it, or replace it with your current dictionary?"
                alert.addButton(withTitle: "Use existing")
                alert.addButton(withTitle: "Replace")
                alert.addButton(withTitle: "Cancel")
                NSApp.activate()
                switch alert.runModal() {
                case .alertFirstButtonReturn: break
                case .alertSecondButtonReturn: replace = true
                default: return
                }
                guard try read(target, custom: custom) == existing,
                      try read(file, custom: usesCustomLocation) == source else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
            try select(folder: folder, replaceExisting: replace)
        }
        catch { notify("Could not switch dictionaries. Check folder access and the dictionary file.") }
    }

    static func prefill(from board: NSPasteboard) -> String? {
        let blocked: Set<NSPasteboard.PasteboardType> = [
            .init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType")
        ]
        let generation = board.changeCount
        guard let types = board.types, blocked.isDisjoint(with: types),
              let value = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, value.count <= 40, value.split(whereSeparator: \.isWhitespace).count <= 4,
              generation == board.changeCount else { return nil }
        return value
    }

    func addWord() {
        reloadIfChanged()
        guard problem == nil else { notify("Check the dictionary file and folder before adding words."); return }
        let alert = NSAlert()
        alert.messageText = "Add to Personal Dictionary"
        alert.informativeText = "Type the spelling you want. To fix a recurring mistake, also type what InkVoice wrote instead. Only enter text you want saved."
        let spelling = NSTextField(frame: NSRect(x: 0, y: 30, width: 300, height: 24))
        spelling.placeholderString = "Correct spelling"
        let heard = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        heard.stringValue = Self.prefill(from: .general) ?? ""
        heard.placeholderString = "InkVoice wrote (optional)"
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 54))
        fields.addSubview(spelling)
        fields.addSubview(heard)
        alert.accessoryView = fields
        alert.window.initialFirstResponder = spelling
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        add(term: spelling.stringValue, alias: heard.stringValue)
    }

    private func add(term: String, alias: String) {
        reloadIfChanged()
        guard problem == nil else { notify("Check the dictionary file before adding words."); return }
        let updated = Vocabulary.adding(term: term, alias: alias, to: entries)
        guard updated != entries else { return }
        let before = vocabulary.conflicts
        if let clash = Vocabulary(updated).conflicts.first(where: { !before.contains($0) }) {
            let wanted = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let others = clash.terms.filter { $0.lowercased() != wanted }
            let owner = others.isEmpty ? "another entry" : others.map { $0.isEmpty ? "the removed words" : "“\($0)”" }.joined(separator: ", ")
            notify("“\(clash.phrase)” is already used by \(owner).",
                   detail: "Nothing was added. Remove it there, or add this word with a different “InkVoice wrote” text.\n\nDictionary file:\n\(file.path)",
                   offerEdit: true)
            return
        }
        let checker = NSSpellChecker.shared
        let fresh = Vocabulary([VocabularyEntry(term: term.trimmingCharacters(in: .whitespacesAndNewlines),
                                                aliases: [alias.trimmingCharacters(in: .whitespacesAndNewlines)])])
        guard !fresh.isEmpty else {
            notify("Enter a word or add a spoken form without punctuation.")
            return
        }
        let warning = fresh.ordinaryWordWarnings {
            // Words taught to macOS belong to the user, so they are not ordinary language.
            !checker.hasLearnedWord($0) && checker.checkSpelling(
                of: $0, startingAt: 0, language: "en", wrap: false,
                inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }.first
        if let warning, !confirm(warning + " Add it anyway?") { return }
        do { try save(updated) }
        catch { notify("Could not save. Check the dictionary for changes and try again.") }
    }

    /// Fillers are ordinary dictionary entries, so removing their lines from the file undoes this.
    func addFillerWords() {
        reloadIfChanged()
        guard problem == nil else { notify("Check the dictionary file and folder before adding words."); return }
        let updated = Vocabulary.addingFillers(to: entries)
        guard updated != entries else {
            notify("Filler words are already in your dictionary.")
            return
        }
        let before = vocabulary.conflicts
        if let clash = Vocabulary(updated).conflicts.first(where: { !before.contains($0) }) {
            let owner = clash.terms.contains("") ? "the removed words" : "another entry"
            notify("“\(clash.phrase)” is already used by \(owner).",
                   detail: "Nothing was added. Remove it there first.\n\nDictionary file:\n\(file.path)",
                   offerEdit: true)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Remove filler words from dictation?"
        alert.informativeText = "InkVoice will leave out “uh”, “um”, “erm”, “hmm” and their longer spellings. Delete their lines in the dictionary file to stop."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try save(updated) }
        catch { notify("Could not save. Check the dictionary for changes and try again.") }
    }

    private func confirm(_ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func notify(_ message: String, detail: String? = nil, offerEdit: Bool = false) {
        let alert = NSAlert()
        alert.messageText = message
        if let detail { alert.informativeText = detail }
        alert.addButton(withTitle: "OK")
        if offerEdit { alert.addButton(withTitle: "Edit dictionary file…") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { edit() }
    }
}
