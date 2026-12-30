import Testing
import InkVoiceCore

@Suite struct SentenceCaseTests {
    @Test func sentenceBoundariesKeepTheCapital() {
        for left in ["Done. ", "Done.", "Really? ", "Stop! ", "He said \"go.\" ", "Done…", "a\n", "a\n  ", "x\n- "] {
            #expect(SentenceCase.startsSentence(after: left, reachedStart: false) == true, "\(left)")
        }
        #expect(SentenceCase.startsSentence(after: "   ", reachedStart: true) == true)
        #expect(SentenceCase.startsSentence(after: "", reachedStart: true) == true)
        #expect(SentenceCase.startsSentence(after: "# ", reachedStart: true) == true)
    }

    @Test func everythingElseIsMidSentence() {
        for left in ["if the ", "if the", "well, ", "note: ", "a - ", "(see ", "5 "] {
            #expect(SentenceCase.startsSentence(after: left, reachedStart: false) == false, "\(left)")
        }
    }

    @Test func tooLittleContextIsUnknown() {
        #expect(SentenceCase.startsSentence(after: "   ", reachedStart: false) == nil)
    }

    @Test func lowercasesOnlyTheFirstLetter() {
        #expect(SentenceCase.lowercasingFirstWord(of: "When the") == "when the")
        #expect(SentenceCase.lowercasingFirstWord(of: "But what?") == "but what?")
        #expect(SentenceCase.lowercasingFirstWord(of: "Let us have a Mac") == "let us have a Mac")
    }

    @Test func protectedWordsStayCapitalized() {
        #expect(SentenceCase.lowercasingFirstWord(of: "I said") == "I said")
        #expect(SentenceCase.lowercasingFirstWord(of: "I'm here") == "I'm here")
        #expect(SentenceCase.lowercasingFirstWord(of: "I’ll go") == "I’ll go")
        #expect(SentenceCase.lowercasingFirstWord(of: "API calls") == "API calls")
        #expect(SentenceCase.lowercasingFirstWord(of: "McDonald is") == "McDonald is")
        #expect(SentenceCase.lowercasingFirstWord(of: "Moonspire is") { $0 == "Moonspire" } == "Moonspire is")
        #expect(SentenceCase.lowercasingFirstWord(of: "5 apples") == "5 apples")
        #expect(SentenceCase.lowercasingFirstWord(of: "") == "")
    }

    @Test func dropsThePeriodOnlyBeforeLowercaseContinuation() {
        #expect(SentenceCase.droppingFinalPeriod(of: "when the.", before: " the end") == "when the")
        #expect(SentenceCase.droppingFinalPeriod(of: "when the.", before: "end") == "when the")
        #expect(SentenceCase.droppingFinalPeriod(of: "when the.", before: " The end") == "when the.")
        #expect(SentenceCase.droppingFinalPeriod(of: "when the.", before: "") == "when the.")
        #expect(SentenceCase.droppingFinalPeriod(of: "when the.", before: "\nnext") == "when the.")
        #expect(SentenceCase.droppingFinalPeriod(of: "wait...", before: " end") == "wait...")
        #expect(SentenceCase.droppingFinalPeriod(of: "really?", before: " end") == "really?")
    }
}
