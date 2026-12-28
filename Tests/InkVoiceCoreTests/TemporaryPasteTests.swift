import AppKit
import Testing
import InkVoiceCore

@MainActor
@Test func richClipboardRoundTrip() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let first = NSPasteboardItem()
    first.setString("Before", forType: .string)
    first.setString("<b>Before</b>", forType: .html)
    let second = NSPasteboardItem()
    second.setString("Second", forType: .string)
    try #require(board.writeObjects([first, second]))
    let paste = try #require(TemporaryPaste("Synthetic phrase", on: board))
    #expect(board.string(forType: .string) == "Synthetic phrase")
    #expect(paste.restore())
    let items = try #require(board.pasteboardItems)
    try #require(items.count == 2)
    #expect(items[0].string(forType: .html) == "<b>Before</b>")
    #expect(items[1].string(forType: .string) == "Second")
}

@MainActor
@Test func copyDuringPasteWins() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    let first = try #require(TemporaryPaste("Example", on: board))
    #expect(first.restore())
    #expect(board.string(forType: .string) == nil)
    let second = try #require(TemporaryPaste("Example", on: board))
    board.clearContents()
    board.setString("New selection", forType: .string)
    #expect(!second.isCurrent)
    #expect(second.restore())
    #expect(board.string(forType: .string) == "New selection")
}

@MainActor
@Test func screenshotOnTheClipboardSurvivesAPaste() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let png = Data((0..<4096).map { UInt8($0 % 251) })
    let image = NSPasteboardItem()
    image.setData(png, forType: .png)
    try #require(board.writeObjects([image]))
    let paste = try #require(TemporaryPaste("Dictated text", on: board))
    #expect(board.string(forType: .string) == "Dictated text")
    #expect(paste.restore())
    #expect(board.data(forType: .png) == png)
    #expect(board.string(forType: .string) == nil)
}
