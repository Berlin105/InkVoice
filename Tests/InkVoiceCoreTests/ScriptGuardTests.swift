import InkVoiceCore
import Testing

@Test func detectOnlyAlphabeticScalarsOutsideLatinBlocks() {
    #expect(!ScriptGuard.hasForeignScript("A café, một 🪶!"))
    #expect(ScriptGuard.hasForeignScript("Blue небо"))
    #expect(ScriptGuard.hasForeignScript("空"))
}

@Test func alignRunsAgainstTheSamePreview() {
    #expect(ScriptGuard.repair("A синее небо.", previous: "A blue sky") == "A blue sky")
    #expect(ScriptGuard.repair("A небо above.", previous: "A blue sky above") == "A blue sky above.")
    #expect(ScriptGuard.repair("синий and зелёный", previous: "blue and green") == "blue and green")
    #expect(ScriptGuard.repair("A  blue sky", previous: "") == "A  blue sky")
}

@Test func dropUnexpectedWordsWhenNoLatinReadingExists() {
    #expect(ScriptGuard.repair("Blue небо above", previous: "") == "Blue above")
    #expect(ScriptGuard.repair("небо", previous: "небо") == "")
    #expect(ScriptGuard.repair("небо", previous: "") == "")
}

@Test func cyrillicWordGoesBackToEarlierReading() {
    #expect(ScriptGuard.repair("I read Дарманут today", previous: "I read Dharma today") == "I read Dharma today")
    #expect(ScriptGuard.repair("I read Дарма нут today", previous: "I read Dharma today") == "I read Dharma today")
    #expect(ScriptGuard.repair("Say it again Дарманут", previous: "Say it again Dharma") == "Say it again Dharma")
}

@Test func foreignWordIsDroppedWithoutEarlierReading() {
    #expect(ScriptGuard.repair("Hello Дарманут", previous: "") == "Hello")
    #expect(ScriptGuard.repair("Café déjà vu", previous: "") == "Café déjà vu")
}
