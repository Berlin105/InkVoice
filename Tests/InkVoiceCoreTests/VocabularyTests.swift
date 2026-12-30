import Foundation
import Testing
@testable import InkVoiceCore

private let sample = Vocabulary([
    VocabularyEntry(term: "Veloran", aliases: ["valor an", "velo ran"]),
    VocabularyEntry(term: "Zelvona", aliases: ["zel vona"]),
    VocabularyEntry(term: "Moonspire", aliases: ["moon spire"]),
    VocabularyEntry(term: "Moon", aliases: [])
])

@Test func replacesAliasesAndFixesCase() {
    #expect(sample.apply(to: "Valor an and zel vona went to moonspire.") == "Veloran and Zelvona went to Moonspire.")
    #expect(sample.apply(to: "veloran waited") == "Veloran waited")
}

@Test func longestPhraseWinsAndPunctuationSurvives() {
    #expect(sample.apply(to: "Past the moon spire, again.") == "Past the Moonspire, again.")
    #expect(sample.apply(to: "Past the moon-spire.") == "Past the Moonspire.")
    #expect(sample.apply(to: "The moon rose.") == "The Moon rose.")
}

@Test func onlyWholeWordsAndNeverAcrossPunctuation() {
    #expect(sample.apply(to: "The zel vonanse and velo, ran.") == "The zel vonanse and velo, ran.")
    #expect(sample.apply(to: "Unchanged, as spoken.") == "Unchanged, as spoken.")
}

@Test func ambiguousAliasesAreDroppedAndReported() {
    let vocabulary = Vocabulary([
        VocabularyEntry(term: "Veloran", aliases: ["vel"]),
        VocabularyEntry(term: "Velora", aliases: ["vel"])
    ])
    #expect(vocabulary.conflicts == [VocabularyConflict(phrase: "vel", terms: ["Velora", "Veloran"])])
    #expect(vocabulary.apply(to: "vel and velora") == "vel and Velora")
}

@Test func emptyVocabularyLeavesTextAlone() {
    #expect(Vocabulary([]).apply(to: "anything at all") == "anything at all")
}

@Test func ordinaryWordsAreFlagged() {
    let common: Set<String> = ["moon", "will"]
    let vocabulary = Vocabulary([
        VocabularyEntry(term: "Moonspire", aliases: ["moon", "moon spire"]),
        VocabularyEntry(term: "Will", aliases: []),
        VocabularyEntry(term: "Veloran", aliases: ["valor an"])
    ])
    let warnings = vocabulary.ordinaryWordWarnings { common.contains($0.lowercased()) }
    #expect(warnings.count == 2)
    #expect(warnings[0].contains("\"moon\""))
    #expect(warnings[1].contains("Every \"will\""))
}

@Test func readsTheShortAndLongFileFormats() throws {
    let short = Data(#"{"Zelvona": ["zel vona"], "Moonspire": []}"#.utf8)
    let long = Data(#"[{"term": "Zelvona", "aliases": ["zel vona"]}, {"term": "Moonspire"}]"#.utf8)
    let expected = [VocabularyEntry(term: "Moonspire"), VocabularyEntry(term: "Zelvona", aliases: ["zel vona"])]
    #expect(try Vocabulary.entries(fromJSON: short) == expected)
    #expect(try Vocabulary.entries(fromJSON: long).count == 2)
}

@Test func oneAliasCoversEveryCapitalization() throws {
    let vocabulary = Vocabulary(try Vocabulary.entries(fromJSON: Data(#"{"Veloran": ["Vellorin"]}"#.utf8)))
    for spoken in ["Vellorin", "vellorin", "VELLORIN", "vElLoRiN"] {
        #expect(vocabulary.apply(to: "Then \(spoken) left.") == "Then Veloran left.")
    }
}

@Test func addingKeepsTheExistingSpellingAndSkipsRepeats() {
    let start = [VocabularyEntry(term: "Moonspire", aliases: ["moon spire"])]
    let more = Vocabulary.adding(term: "moonspire", alias: "Moon Spire", to: start)
    #expect(more == start)
    let added = Vocabulary.adding(term: "MOONSPIRE", alias: "moon sphere", to: start)
    #expect(added == [VocabularyEntry(term: "Moonspire", aliases: ["moon spire", "moon sphere"])])
    #expect(Vocabulary.adding(term: "Zelvona", to: start).last == VocabularyEntry(term: "Zelvona"))
    #expect(Vocabulary.adding(term: "  ", alias: "x", to: start) == start)
}

@Test func writtenFileReadsBackUnchanged() throws {
    let entries = [VocabularyEntry(term: "Zelvona", aliases: ["zel vona", "zel \"vo\" na"]),
                   VocabularyEntry(term: "zel'vona", aliases: [])]
    let data = Vocabulary.json(for: entries)
    #expect(try Vocabulary.entries(fromJSON: data).sorted { $0.term < $1.term } == entries.sorted { $0.term < $1.term })
    #expect(try Vocabulary.entries(fromJSON: Vocabulary.json(for: [])).isEmpty)
}

@Test func preservesQuotesAndContractions() {
    #expect(sample.apply(to: "'moon spire' and ‘zel vona’") == "'Moonspire' and ‘Zelvona’")
    #expect(sample.apply(to: "Veloran’s moonlight") == "Veloran’s moonlight")
    #expect(sample.apply(to: "valor\nan") == "valor\nan")
}

@Test func ambiguousLongMatchBlocksShorterRules() {
    let vocabulary = Vocabulary([
        .init(term: "Moonspire", aliases: ["moon spire"]),
        .init(term: "Moonspirex", aliases: ["moon spire"]),
        .init(term: "Moon"), .init(term: "Spire")
    ])
    #expect(vocabulary.apply(to: "moon spire, moon") == "moon spire, Moon")
}

@Test func punctuationCannotBroadenAnAlias() {
    let vocabulary = Vocabulary([.init(term: "C++", aliases: ["see plus plus"])])
    #expect(vocabulary.apply(to: "A, B, C and see plus plus.") == "A, B, C and C++.")
}

@Test func invalidTermsCannotEraseRecognizedWords() {
    for json in [#"{" ": ["example"]}"#, #"[{"term":"Zelvona"},{"term":"Zelvona"}]"#] {
        #expect(throws: (any Error).self) { try Vocabulary.entries(fromJSON: Data(json.utf8)) }
    }
}

private let fillers = Vocabulary(Vocabulary.addingFillers(to: [VocabularyEntry(term: "Moonspire", aliases: ["moon spire"])]))

@Test func fillerEntriesRemoveWordsAndTheirCommas() {
    #expect(fillers.apply(to: "I, um, think so.") == "I think so.")
    #expect(fillers.apply(to: "I think um that works") == "I think that works")
    #expect(fillers.apply(to: "It works, uh.") == "It works.")
    #expect(fillers.apply(to: "Well, uh, UHM, so") == "Well so")
    #expect(fillers.apply(to: "Hello, um...") == "Hello...")
}

@Test func fillerAtTheStartKeepsSentenceCapitalization() {
    #expect(fillers.apply(to: "Um, so we start") == "So we start")
    #expect(fillers.apply(to: "Um, uh, hello") == "Hello")
    #expect(fillers.apply(to: "Done. Uh, next") == "Done. Next")
    #expect(fillers.apply(to: "Hmm, moon spire") == "Moonspire")
    #expect(fillers.apply(to: "we um start") == "we start")
}

@Test func fillerOnlyTextBecomesEmpty() {
    #expect(fillers.apply(to: "Um.") == "")
    #expect(fillers.apply(to: "Uh, um...") == "")
}

@Test func fillersInsideOtherWordsOrJoinedFormsStay() {
    #expect(fillers.apply(to: "Uh-huh, humming at um.com") == "Uh-huh, humming at um.com")
    #expect(fillers.apply(to: "The umbrella") == "The umbrella")
}

@Test func emptySpellingEntryRemovesItsWords() throws {
    let entries = try Vocabulary.entries(fromJSON: Data(#"{"": ["uh", "uhh"], "Moonspire": ["moon spire"]}"#.utf8))
    let vocabulary = Vocabulary(entries)
    #expect(vocabulary.apply(to: "Well, uhh, moon spire and uh") == "Well Moonspire and")
    #expect(vocabulary.conflicts.isEmpty)
    #expect(Vocabulary(Vocabulary.addingFillers(to: [])).ordinaryWordWarnings { _ in true }.isEmpty)
    let claimed = Vocabulary(entries + [VocabularyEntry(term: "Uh", aliases: ["uh"])])
    #expect(claimed.conflicts.map(\.phrase) == ["uh"])
    #expect(claimed.apply(to: "Well, uh, so") == "Well, uh, so")
}

@Test func addingFillersMergesIntoTheEmptySpellingEntry() throws {
    let mine = [VocabularyEntry(term: "", aliases: ["Um", "like totally"]), VocabularyEntry(term: "UM", aliases: ["you em"])]
    let result = Vocabulary.addingFillers(to: mine)
    #expect(result.count == 2)
    #expect(result[1] == mine[1])
    #expect(result[0].aliases.prefix(2) == ["Um", "like totally"])
    #expect(result[0].aliases.filter { $0.lowercased() == "um" }.count == 1)
    #expect(Vocabulary.addingFillers(to: result) == result)
    let fresh = Vocabulary.addingFillers(to: [])
    #expect(fresh == [VocabularyEntry(term: "", aliases: Vocabulary.fillerWords)])
    let reread = try Vocabulary.entries(fromJSON: Vocabulary.json(for: fresh))
    #expect(reread == fresh)
}
