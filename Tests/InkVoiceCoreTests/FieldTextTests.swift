import Testing
import InkVoiceCore

@Suite struct FieldTextTests {
    private let start = FieldState(caret: 4, length: 10)

    @Test func spacingAtWordBoundaries() {
        #expect(FieldText.spaced("blue", left: "a", right: "b", continuing: false) == " blue ")
        #expect(FieldText.spaced("blue", left: "(", right: ")", continuing: false) == "blue")
        #expect(FieldText.spaced("blue", left: "\n", right: ".", continuing: true) == "blue")
        #expect(FieldText.spaced(", blue", left: "e", right: " ", continuing: true) == ", blue")
        #expect(FieldText.spaced(" blue ", left: "a", right: "2", continuing: false) == " blue ")
    }

    @Test func missingNeighborAddsSpaceOnlyWhenContinuing() {
        #expect(FieldText.spaced("Next", left: nil, right: nil, continuing: true) == " Next")
        #expect(FieldText.spaced("Next", left: nil, right: nil, continuing: false) == "Next")
    }

    @Test func sameLengthEditCannotStandInForDictation() {
        #expect(!FieldText.confirmsPaste("blue", origin: start, caret: 8, length: 14, insertedRange: "pink"))
        #expect(!FieldText.confirmsPaste("blue", origin: start, caret: 4, length: 10, insertedRange: "blue"))
        #expect(!FieldText.confirmsPaste("blue", origin: start, caret: nil, length: nil, insertedRange: nil))
    }

    @Test func whitespaceAndUnicodeInReportedRange() {
        #expect(FieldText.confirmsPaste("a 🪶", origin: start, caret: 8, length: 14, insertedRange: "a\n🪶"))
        #expect(!FieldText.confirmsPaste("a 🪶", origin: start, caret: 7, length: 13, insertedRange: "a 🪶"))
    }

    @Test func conflictingMeasurementsRequireTextEvidence() {
        #expect(!FieldText.confirmsPaste("blue", origin: start, caret: 8, length: 10, insertedRange: nil))
        #expect(!FieldText.confirmsPaste("blue", origin: start, caret: 4, length: 14, insertedRange: nil))
        #expect(FieldText.confirmsPaste("blue", origin: start, caret: 8, length: 14, insertedRange: nil))
        #expect(FieldText.confirmsPaste("blue", origin: start, caret: nil, length: 14, insertedRange: nil))
        #expect(FieldText.confirmsPaste("blue", origin: start, caret: 8, length: nil, insertedRange: nil))
    }
}

@Test func webPasteComparesDraftChanges() {
    #expect(FieldText.confirmsPaste("blue sky", before: "blue sky", after: "blue sky blue\nsky"))
    #expect(FieldText.confirmsPaste("blue", before: "a bright blue sky", after: "a blue sky"))
    #expect(FieldText.confirmsPaste("blue", before: "blue sky", after: "blue lake"))
    #expect(!FieldText.confirmsPaste("blue", before: nil, after: ""))
    #expect(!FieldText.confirmsPaste("blue", before: "blue", after: "blue"))
}

@Suite struct ReportedFieldTextTests {
    @Test func textAlreadyInTheFieldDoesNotConfirmAPaste() {
        #expect(!FieldText.confirmsPaste("see you soon", before: "Hi, see you soon", after: "Hi, see you soon"))
    }

    @Test func aSecondCopyOfTheTextConfirmsAPaste() {
        #expect(FieldText.confirmsPaste("see you soon", before: "see you soon", after: "see you soon see you soon"))
    }

    @Test func newTextConfirmsAPasteWhateverTheLineBreaks() {
        #expect(FieldText.confirmsPaste("one two", before: "", after: "one\ntwo"))
        #expect(FieldText.confirmsPaste("one two", before: nil, after: "Note: one  two"))
    }

    @Test func anEmptyOrMissingValueNeverConfirmsAPaste() {
        #expect(!FieldText.confirmsPaste("hello", before: "x", after: ""))
        #expect(!FieldText.confirmsPaste("hello", before: "x", after: nil))
    }

    @Test func aWordInsideAnEarlierWordDoesNotConfirmAPaste() {
        #expect(!FieldText.confirmsPaste("yes", before: "yesterday", after: "yesterday"))
        #expect(FieldText.confirmsPaste("yes", before: "yesterday", after: "yesterday yes"))
    }

    @Test func pastingOverASelectionThatHeldTheSameWordConfirmsAPaste() {
        #expect(FieldText.confirmsPaste("Tuesday", before: "Send on Tuesday", after: "Tuesday"))
        #expect(!FieldText.confirmsPaste("Tuesday", before: "Tuesday", after: "Tuesday"))
    }

    @Test func returnIsSkippedOnlyWhenTheFieldReportsOtherContent() {
        #expect(ReturnPlan.after(shows: true) == .sendNow)
        #expect(ReturnPlan.after(shows: nil) == .sendAfterPause)
        #expect(ReturnPlan.after(shows: false) == .skip)
    }
}
