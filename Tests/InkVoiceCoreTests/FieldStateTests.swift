import Testing
import InkVoiceCore

@Test func caretFollowsOurOwnInsertion() {
    let before = FieldState(caret: 4, length: 10)
    #expect(before.following(" Café 🪶", insertedAt: before) == FieldState(caret: 12, length: 18))
    let moved = FieldState(caret: 2, length: 10)
    #expect(moved.following(" Next.", insertedAt: before) == moved)
}

@Test func queuedSegmentsFollowOnlyMatchingSnapshots() {
    let first = FieldState(caret: 0, length: nil)
    let second = first.following("One.", insertedAt: first)
    let third = second.following(" Two.", insertedAt: second)
    #expect(third == FieldState(caret: 9, length: nil))
    #expect(third.following(" Two.", insertedAt: second) == third)
    let edited = FieldState(caret: 4, length: 12)
    #expect(edited.following(" Two.", insertedAt: second) == edited)
}

@Test func replacementConsumesTheOriginalSelectionOnlyOnce() {
    let before = FieldState(caret: 2, length: 9, selectedText: "a🪶")
    let next = before.following("stone", insertedAt: before)
    #expect(next == FieldState(caret: 7, length: 11))
    #expect(next.inserting(" wall") == FieldState(caret: 12, length: 16))
    let changed = FieldState(caret: 2, length: 9, selectedText: "cat")
    #expect(changed.following("stone", insertedAt: before) == changed)
}

@Test func unchangedLengthAloneCannotConfirmReplacement() {
    let origin = FieldState(caret: 2, length: 9, selectedText: "copy")
    #expect(!FieldText.confirmsPaste("move", origin: origin, caret: 2, length: 9, insertedRange: nil))
    #expect(!FieldText.confirmsPaste("move", origin: origin, caret: 6, length: 9, insertedRange: "copy"))
    #expect(FieldText.confirmsPaste("move", origin: origin, caret: 6, length: 9, insertedRange: "move"))
    #expect(FieldText.confirmsPaste("go", origin: origin, caret: 4, length: 7, insertedRange: nil))
}
