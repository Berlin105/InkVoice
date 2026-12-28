import AppKit
import InkVoiceCore
import Testing
@testable import InkVoiceApp

private let first = [VocabularyEntry(term: "Moonspire", aliases: ["moon spire"])]
private let second = [VocabularyEntry(term: "Zelvona", aliases: ["zel vona"])]

@MainActor
private func withStore(_ check: (PersonalDictionary, URL, UserDefaults) throws -> Void) throws {
    let suite = "InkVoiceTests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let other = root.appendingPathComponent("Synthetic Folder")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
    try check(PersonalDictionary(defaultFolder: root.appendingPathComponent("Default"), defaults: defaults),
              other, defaults)
}

@Test @MainActor func adoptsExistingFileWithoutChangingEitherDictionary() throws {
    try withStore { store, other, defaults in
        let original = store.file
        #expect(!FileManager.default.fileExists(atPath: original.path))
        try store.save(first)
        let destination = other.appendingPathComponent(original.lastPathComponent)
        let data = Vocabulary.json(for: second)
        try data.write(to: destination)
        try store.select(folder: other)
        #expect(store.apply(to: "zel vona") == "Zelvona")
        #expect(try Data(contentsOf: destination) == data)
        #expect(try Data(contentsOf: original) == Vocabulary.json(for: first))
        let reopened = PersonalDictionary(defaultFolder: original.deletingLastPathComponent(), defaults: defaults)
        #expect(reopened.entries == second)
        try reopened.select(folder: nil)
        #expect(!reopened.usesCustomLocation)
        #expect(reopened.entries == first)
        #expect(try Data(contentsOf: destination) == data)
    }
}

@Test @MainActor func reconnectingFolderKeepsLastGoodEntries() throws {
    try withStore { store, other, _ in
        try store.save(first)
        try store.select(folder: other)
        #expect(try Data(contentsOf: store.file) == Vocabulary.json(for: first))
        let offline = other.appendingPathExtension("offline")
        try FileManager.default.moveItem(at: other, to: offline)
        #expect(store.apply(to: "moon spire") == "Moonspire")
        #expect(store.problem != nil)
        #expect(throws: (any Error).self) { try store.save(second) }
        #expect(!FileManager.default.fileExists(atPath: other.path))
        try FileManager.default.moveItem(at: offline, to: other)
        store.reloadIfChanged()
        #expect(store.problem == nil)
        try store.save(second)
        #expect(store.entries == second)
    }
}

@Test @MainActor func externalEditsAndInvalidFilesAreProtected() throws {
    try withStore { store, other, _ in
        try store.save(first)
        try Vocabulary.json(for: second).write(to: store.file)
        #expect(throws: (any Error).self) { try store.save(first) }
        #expect(store.apply(to: "zel vona") == "Zelvona")
        let broken = Data("{".utf8)
        try broken.write(to: store.file)
        #expect(store.apply(to: "zel vona") == "Zelvona")
        #expect(store.problem != nil)
        #expect(throws: (any Error).self) { try store.save(first) }
        #expect(try Data(contentsOf: store.file) == broken)
        try Vocabulary.json(for: first).write(to: store.file)
        #expect(store.apply(to: "moon spire") == "Moonspire")
        #expect(store.problem == nil)
        try broken.write(to: other.appendingPathComponent(store.file.lastPathComponent))
        #expect(throws: (any Error).self) { try store.select(folder: other) }
        #expect(!store.usesCustomLocation)
        #expect(store.entries == first)
    }
}

@Test @MainActor func emptyFolderDoesNotReusePreviousEntries() throws {
    try withStore { store, other, _ in
        try store.save(first)
        try FileManager.default.removeItem(at: store.file)
        try store.select(folder: other)
        #expect(store.entries.isEmpty)
        #expect(store.apply(to: "moon spire") == "moon spire")
        #expect(!FileManager.default.fileExists(atPath: store.file.path))
    }
}

@Test @MainActor func linkedDestinationCannotRedirectDictionaryWrites() throws {
    try withStore { store, other, _ in
        try store.save(first)
        let link = other.appendingPathComponent(store.file.lastPathComponent)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: store.file)
        #expect(throws: (any Error).self) { try store.select(folder: other) }
        #expect(!store.usesCustomLocation)
        #expect(try Data(contentsOf: store.file) == Vocabulary.json(for: first))
    }
}

@Test @MainActor func replaceDictionaryInEitherDirection() throws {
    try withStore { store, other, _ in
        try store.save(first)
        let destination = other.appendingPathComponent(store.file.lastPathComponent)
        try Vocabulary.json(for: second).write(to: destination)
        try store.select(folder: other, replaceExisting: true)
        #expect(store.entries == first)
        try store.save(second)
        try store.select(folder: nil, replaceExisting: true)
        #expect(store.entries == second)
        #expect(try Data(contentsOf: destination) == Vocabulary.json(for: second))
    }
}

@Test @MainActor func prefillSkipsSensitiveAndLongClipboardItems() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    for value in ["  moon spire  ", "one two three four five", String(repeating: "a", count: 41)] {
        board.clearContents()
        board.setString(value, forType: .string)
        #expect(PersonalDictionary.prefill(from: board) == (value.contains("moon") ? "moon spire" : nil))
    }
    for name in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
        board.clearContents()
        board.setString("moon spire", forType: .string)
        board.setData(Data(), forType: .init(name))
        #expect(PersonalDictionary.prefill(from: board) == nil)
    }
}
