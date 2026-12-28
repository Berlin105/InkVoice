import Foundation

/// Case-insensitive word edit distance. Punctuation separates words; contractions
/// retain their apostrophes. This metric does not measure punctuation or fidelity.
public struct WordErrorScore: Codable, Equatable, Sendable {
    public let referenceWords: Int
    public let hypothesisWords: Int
    public let wordErrors: Int
    /// Undefined for an empty reference; inspect wordErrors for hallucinations.
    public var wordErrorRate: Double? {
        referenceWords == 0 ? nil : Double(wordErrors) / Double(referenceWords)
    }

    public static func compare(reference: String, hypothesis: String) -> Self {
        let expected = words(reference)
        let actual = words(hypothesis)
        var previous = Array(0...actual.count)
        for (i, word) in expected.enumerated() {
            var current = [i + 1]
            for (j, candidate) in actual.enumerated() {
                current.append(min(
                    previous[j + 1] + 1,
                    current[j] + 1,
                    previous[j] + (word == candidate ? 0 : 1)
                ))
            }
            previous = current
        }
        return Self(referenceWords: expected.count, hypothesisWords: actual.count,
                    wordErrors: previous[actual.count])
    }

    private static func words(_ text: String) -> [String] {
        let normalized = text.lowercased().replacingOccurrences(of: "’", with: "'")
        return normalized.split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
    }
}
