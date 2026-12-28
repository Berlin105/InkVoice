import Testing
@testable import InkVoiceCore

@Test func normalizationAndContractions() {
    #expect(WordErrorScore.compare(reference: "Veloran, don't wait!", hypothesis: "veloran don’t wait").wordErrors == 0)
    #expect(WordErrorScore.compare(reference: "moon-spire", hypothesis: "moon spire").wordErrors == 0)
}

@Test func editsAndRepetitions() {
    let score = WordErrorScore.compare(reference: "the blue bird sings", hypothesis: "the red bird sings today")
    #expect(score.wordErrors == 2)
    #expect(score.wordErrorRate == 0.5)
    #expect(WordErrorScore.compare(reference: "I I meant that", hypothesis: "I meant that").wordErrors == 1)
    #expect(WordErrorScore.compare(reference: "one two", hypothesis: "two one").wordErrors == 2)
}

@Test func silenceAndMissingSpeech() {
    let silence = WordErrorScore.compare(reference: "", hypothesis: "invented words")
    #expect(silence.wordErrors == 2)
    #expect(silence.wordErrorRate == nil)
    #expect(WordErrorScore.compare(reference: "one two three", hypothesis: "").wordErrorRate == 1)
    #expect(WordErrorScore.compare(reference: "", hypothesis: "").wordErrors == 0)
}
