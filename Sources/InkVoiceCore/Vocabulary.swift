import Foundation

public struct VocabularyEntry: Codable, Equatable, Sendable {
    public let term: String
    public let aliases: [String]

    public init(term: String, aliases: [String] = []) {
        self.term = term
        self.aliases = aliases
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        term = try values.decode(String.self, forKey: .term)
        aliases = try values.decodeIfPresent([String].self, forKey: .aliases) ?? []
    }
}

/// Two entries claim the same spoken form. Neither is applied.
public struct VocabularyConflict: Equatable, Sendable {
    public let phrase: String
    public let terms: [String]
}

/// Deterministic spelling fixes for recognized text. Whole words only, case-insensitive,
/// longest phrase first. Text outside a match is never changed. A term also matches
/// itself, so "moonspire" becomes "Moonspire". An entry with an empty spoken form,
/// The entry with an empty spelling, {"": ["uh", "um"]}, removes its words instead,
/// along with the commas around them.
public struct Vocabulary: Sendable {
    private struct Rule: Sendable {
        let words: [String]
        let term: String?
        var removes = false
    }

    private let rules: [String: [Rule]]
    private let entries: [VocabularyEntry]
    public let conflicts: [VocabularyConflict]

    public init(_ entries: [VocabularyEntry]) {
        self.entries = entries
        var claims: [[String]: Set<String>] = [:]
        var removing: Set<[String]> = []
        for entry in entries {
            let owner = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let removes = owner.isEmpty
            for phrase in removes ? entry.aliases : [entry.term] + entry.aliases {
                let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
                let parts = Self.tokens(in: trimmed)
                // Never turn punctuation-heavy spellings into broad rules for a single letter.
                guard parts.first?.range.lowerBound == trimmed.startIndex,
                      parts.last?.range.upperBound == trimmed.endIndex,
                      zip(parts, parts.dropFirst()).allSatisfy({ left, right in
                          Self.separator(trimmed[left.range.upperBound..<right.range.lowerBound])
                      }) else { continue }
                claims[parts.map(\.word), default: []].insert(owner)
                if removes { removing.insert(parts.map(\.word)) }
            }
        }
        var rules: [String: [Rule]] = [:]
        var conflicts: [VocabularyConflict] = []
        for (words, terms) in claims {
            if terms.count > 1 {
                conflicts.append(.init(phrase: words.joined(separator: " "), terms: terms.sorted()))
            }
            // Reserve ambiguous phrases so a shorter rule cannot partially rewrite them.
            rules[words[0], default: []].append(Rule(words: words, term: terms.count == 1 ? terms.first : nil,
                                                      removes: terms.count == 1 && removing.contains(words)))
        }
        self.rules = rules.mapValues { $0.sorted { $0.words.count > $1.words.count } }
        self.conflicts = conflicts.sorted { $0.phrase < $1.phrase }
    }

    public var isEmpty: Bool { rules.isEmpty }

    /// Reads {"Term": ["mishearing", ...]} or the longer [{"term": ..., "aliases": [...]}] form.
    public static func entries(fromJSON data: Data) throws -> [VocabularyEntry] {
        let entries: [VocabularyEntry]
        if let map = try? JSONDecoder().decode([String: [String]].self, from: data) {
            entries = map.keys.sorted().map { VocabularyEntry(term: $0, aliases: map[$0] ?? []) }
        } else {
            entries = try JSONDecoder().decode([VocabularyEntry].self, from: data)
        }
        guard Set(entries.map(\.term)).count == entries.count,
              entries.allSatisfy({ entry in
                  // Only a completely empty spelling is allowed. Blank text is a mistake.
                  (entry.term.isEmpty || !entry.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) &&
                  !entry.term.contains(where: \.isNewline)
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return entries
    }

    /// The short file format, one entry per line so the file stays easy to read and edit.
    public static func json(for entries: [VocabularyEntry]) -> Data {
        func quoted(_ text: String) -> String {
            let data = (try? JSONSerialization.data(withJSONObject: [text], options: [.withoutEscapingSlashes])) ?? Data()
            return String(decoding: data.dropFirst().dropLast(), as: UTF8.self)
        }
        let lines = entries.map { entry in
            "  \(quoted(entry.term)): [\(entry.aliases.map(quoted).joined(separator: ", "))]"
        }
        return Data(("{\n" + lines.joined(separator: ",\n") + (lines.isEmpty ? "" : "\n") + "}\n").utf8)
    }

    /// Hesitation sounds that are never words. Short forms that are also words or
    /// abbreviations ("er", "mm", "ah") are left out.
    public static let fillerWords = ["uh", "uhh", "uhhh", "uhm", "um", "umm", "ummm", "erm", "hmm", "hmmm", "hm"]

    /// Adds the fillers that are not yet listed, regardless of capitalization, to the
    /// entry with an empty spelling.
    public static func addingFillers(to entries: [VocabularyEntry]) -> [VocabularyEntry] {
        var result = entries
        let index = result.firstIndex { $0.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let existing = index.map { result[$0] } ?? VocabularyEntry(term: "")
        let known = Set(existing.aliases.map { $0.lowercased() })
        let missing = fillerWords.filter { !known.contains($0) }
        guard !missing.isEmpty else { return entries }
        let updated = VocabularyEntry(term: existing.term, aliases: existing.aliases + missing)
        if let index { result[index] = updated } else { result.insert(updated, at: 0) }
        return result
    }

    /// Adds a term, or a misheard form to an existing term. A term matches an existing one
    /// regardless of capitalization, and the existing spelling wins. Repeats are ignored.
    public static func adding(term: String, alias: String = "", to entries: [VocabularyEntry]) -> [VocabularyEntry] {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return entries }
        var result = entries
        let index = result.firstIndex { $0.term.lowercased() == term.lowercased() }
        let existing = index.map { result[$0] } ?? VocabularyEntry(term: term)
        var aliases = existing.aliases
        if !alias.isEmpty, !aliases.contains(where: { $0.lowercased() == alias.lowercased() }),
           alias.lowercased() != existing.term.lowercased() {
            aliases.append(alias)
        }
        let updated = VocabularyEntry(term: existing.term, aliases: aliases)
        if let index { result[index] = updated } else { result.append(updated) }
        return result
    }

    /// Single words that are ordinary language and would be rewritten wherever they are
    /// spoken: aliases such as "moon", or terms whose lowercase form differs from the term.
    /// The caller supplies the dictionary check so this type stays free of platform APIs.
    public func ordinaryWordWarnings(isOrdinaryWord: (String) -> Bool) -> [String] {
        var warnings: [String] = []
        for entry in entries where !entry.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let term = entry.term
            for alias in entry.aliases where Self.tokens(in: alias).count == 1 && isOrdinaryWord(alias) {
                warnings.append("\"\(alias)\" is an ordinary word. It would be changed to \"\(term)\" everywhere.")
            }
            if Self.tokens(in: term).count == 1, term != term.lowercased(), isOrdinaryWord(term.lowercased()) {
                warnings.append("\"\(term)\" is an ordinary word. Every \"\(term.lowercased())\" you say would be capitalized.")
            }
        }
        return warnings
    }

    public func apply(to text: String) -> String {
        guard !rules.isEmpty else { return text }
        let found = Self.tokens(in: text)
        var output = ""
        var cursor = text.startIndex
        var capitalizeNext = false
        var removed = false
        func append(_ piece: Substring) {
            guard let first = piece.first else { return }
            output += capitalizeNext && first.isLowercase ? first.uppercased() + piece.dropFirst() : String(piece)
            capitalizeNext = false
        }
        var i = 0
        while i < found.count {
            guard let rule = match(found, at: i, in: text) else { i += 1; continue }
            let first = found[i].range.lowerBound
            let last = found[i + rule.words.count - 1]
            if rule.removes {
                guard Self.standsAlone(first..<last.range.upperBound, in: text) else { i += rule.words.count; continue }
                append(text[cursor..<first])
                cursor = remove(from: first, to: last.range.upperBound, in: text, output: &output,
                                capitalizeNext: &capitalizeNext)
                removed = true
            } else {
                append(text[cursor..<first])
                output += rule.term ?? String(text[first..<last.range.upperBound])
                capitalizeNext = false
                cursor = last.range.upperBound
            }
            i += rule.words.count
        }
        append(text[cursor...])
        // A phrase made only of fillers leaves nothing but punctuation.
        if removed, !output.contains(where: { $0.isLetter || $0.isNumber }) { return "" }
        return output
    }

    private static let stops: Set<Character> = [".", "?", "!", ";", ":", "…"]

    /// "uh-huh" and "um.com" are not fillers.
    private static func standsAlone(_ range: Range<String.Index>, in text: String) -> Bool {
        let joiners: Set<Character> = ["-", "‐", "‑", "–", "—", "_", "/", "\\", "@", "#"]
        if range.lowerBound > text.startIndex, joiners.contains(text[text.index(before: range.lowerBound)]) { return false }
        if range.upperBound < text.endIndex {
            let next = text[range.upperBound]
            if joiners.contains(next) { return false }
            let after = text.index(after: range.upperBound)
            if next == ".", after < text.endIndex, text[after].isLetter || text[after].isNumber { return false }
        }
        return true
    }

    /// Drops a removed word and its commas. Returns where reading continues.
    private func remove(from start: String.Index, to end: String.Index, in text: String,
                        output: inout String, capitalizeNext: inout Bool) -> String.Index {
        func blank(_ c: Character) -> Bool { c == " " || c == "\t" }
        while let c = output.last, blank(c) { output.removeLast() }
        var rest = end
        func skipBlanks() { while rest < text.endIndex, blank(text[rest]) { rest = text.index(after: rest) } }
        skipBlanks()
        let comma = rest < text.endIndex && text[rest] == ","
        if comma { rest = text.index(after: rest); skipBlanks() }
        let next = rest < text.endIndex ? text[rest] : nil
        let closing = next.map { Self.stops.contains($0) } ?? false
        if output.last == ",", comma || closing { output.removeLast() }
        let atStart = output.last.map(\.isNewline) ?? true
        if text[start].isUppercase, atStart || output.last.map({ Self.stops.contains($0) }) == true {
            capitalizeNext = true
        }
        if !atStart, let next, !next.isNewline, !closing, next != "," { output += " " }
        return rest
    }

    private func match(_ found: [(word: String, range: Range<String.Index>)], at i: Int,
                       in text: String) -> Rule? {
        for rule in rules[found[i].word] ?? [] where i + rule.words.count <= found.count {
            var fits = true
            for (offset, word) in rule.words.enumerated() {
                let candidate = found[i + offset]
                if candidate.word != word { fits = false; break }
                if offset > 0 {
                    let gap = text[found[i + offset - 1].range.upperBound..<candidate.range.lowerBound]
                    if !Self.separator(gap) { fits = false; break }
                }
            }
            if fits { return rule }
        }
        return nil
    }

    private static func separator(_ gap: Substring) -> Bool {
        gap.allSatisfy { ($0.isWhitespace && !$0.isNewline) || $0 == "-" }
    }

    private static func tokens(in text: String) -> [(word: String, range: Range<String.Index>)] {
        var result: [(String, Range<String.Index>)] = []
        var start: String.Index?
        func close(at end: String.Index) {
            guard let from = start else { return }
            start = nil
            var token = text[from..<end]
            while token.first == "'" || token.first == "’" { token.removeFirst() }
            while token.last == "'" || token.last == "’" { token.removeLast() }
            guard !token.isEmpty else { return }
            let word = token.lowercased().replacingOccurrences(of: "’", with: "'")
            result.append((word, token.startIndex..<token.endIndex))
        }
        for index in text.indices {
            let c = text[index]
            if c.isLetter || c.isNumber || c == "'" || c == "’" {
                if start == nil { start = index }
            } else {
                close(at: index)
            }
        }
        close(at: text.endIndex)
        return result
    }
}
