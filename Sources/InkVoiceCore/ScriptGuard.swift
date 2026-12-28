import Foundation

/// The multilingual speech model sometimes re-reads an English word as Cyrillic
/// or another script. InkVoice dictates English, so those words go back to the
/// earlier reading of the same speech, or are dropped when there is none.
public enum ScriptGuard {
    public static func hasForeignScript(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isForeign)
    }

    public static func repair(_ text: String, previous: String) -> String {
        guard hasForeignScript(text) else { return text }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let earlier = previous.split(whereSeparator: \.isWhitespace).map(String.init)
        var output = [String]()
        var index = 0
        while index < words.count {
            guard hasForeignScript(words[index]) else {
                output.append(words[index])
                index += 1
                continue
            }
            var end = index
            while end < words.count && hasForeignScript(words[end]) { end += 1 }
            let start = output.count
            if start < earlier.count {
                var stop = start + 1
                if end < words.count {
                    let anchor = bare(words[end])
                    if let found = earlier[start...].firstIndex(where: { bare($0) == anchor }), found > start {
                        stop = found
                    }
                } else {
                    stop = earlier.count
                }
                let kept = earlier[start..<stop].filter { !hasForeignScript($0) }
                output += kept
            }
            index = end
        }
        return output.joined(separator: " ")
    }

    private static func bare(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }

    // Latin, Latin Extended and Latin Extended Additional are English-compatible.
    private static func isForeign(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.properties.isAlphabetic else { return false }
        return !(scalar.value <= 0x24F || (0x1E00...0x1EFF).contains(scalar.value))
    }
}
