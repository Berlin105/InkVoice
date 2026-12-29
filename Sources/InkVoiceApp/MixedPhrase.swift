import Foundation
import InkVoiceCore

/// Keep recognition revisions separate from the literal characters that follow them.
struct MixedPhrase {
    private struct Part {
        let id: Int
        var speech = ""
        var typed = ""
        var deleted = 0
    }
    private var parts = [Part]()
    private(set) var mixed = false
    var latest: Int? { parts.last?.id }

    mutating func begin(_ id: Int) { parts.append(Part(id: id)) }

    mutating func update(_ id: Int, speech: String) {
        guard let i = parts.firstIndex(where: { $0.id == id }) else { return }
        parts[i].speech = speech
    }

    mutating func edit(_ input: String) -> Bool {
        guard !parts.isEmpty else { return false }
        if input.isEmpty {
            guard let i = parts.lastIndex(where: { !$0.typed.isEmpty || $0.speech.count > $0.deleted })
            else { return mixed }
            if parts[i].typed.isEmpty { parts[i].deleted += 1 }
            else { parts[i].typed.removeLast() }
        } else {
            parts[parts.count - 1].typed += input
        }
        mixed = true
        return true
    }

    var display: (text: String, ranges: [NSRange]) {
        var result = ""
        var ranges = [NSRange]()
        func append(_ value: String, typed: Bool) {
            guard !value.isEmpty else { return }
            if let left = result.last, !left.isWhitespace, !"([{“‘".contains(left),
               let right = value.first, !right.isWhitespace, !".,!?;:)]}’”'".contains(right) {
                result += " "
            }
            if typed { ranges.append(NSRange(location: result.utf16.count, length: value.utf16.count)) }
            result += value
        }
        for part in parts {
            append(String(part.speech.dropLast(part.deleted)), typed: false)
            append(part.typed, typed: true)
        }
        return (result, ranges)
    }
}
