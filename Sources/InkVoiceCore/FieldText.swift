import Foundation

/// Spacing and paste confirmation for native and web editors.
public enum FieldText {
    public static func spaced(_ text: String, left: Character?, right: Character?,
                              continuing: Bool) -> String {
        guard let first = text.first, let last = text.last else { return "" }
        let needsGap = left.map { !$0.isWhitespace && !"([{“‘".contains($0) } ?? continuing
        let prefix = needsGap && !first.isWhitespace && !".,!?;:)]}”".contains(first)
        let suffix = !last.isWhitespace && (right.map { $0.isLetter || $0.isNumber } ?? false)
        return (prefix ? " " : "") + text + (suffix ? " " : "")
    }

    /// Editors differ in how they report line breaks and spacing, so compare words only.
    public static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func occurrences(of text: String, in value: String) -> Int {
        let needle = normalized(text)
        let haystack = normalized(value)
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var start = haystack.startIndex
        while let found = haystack.range(of: needle, range: start..<haystack.endIndex) {
            count += 1
            start = found.upperBound
        }
        return count
    }

    /// A paste is confirmed when the text appears more often than before it, or when the field
    /// changed and holds it, as when it replaced a selection that already contained it. Text that
    /// was already in an unchanged field can't stand in for the paste.
    public static func confirmsPaste(_ text: String, before: String?, after: String?) -> Bool {
        guard let after, !after.isEmpty else { return false }
        let now = occurrences(of: text, in: after)
        if now > occurrences(of: text, in: before ?? "") { return true }
        return now > 0 && normalized(after) != normalized(before ?? "")
    }

    /// Require movement from the original position. When the editor also
    /// reports the inserted range, an unrelated edit must not confirm a paste.
    public static func confirmsPaste(_ text: String, origin: FieldState, caret: Int?,
                                     length: Int?, insertedRange: String?) -> Bool {
        let expected = origin.inserting(text)
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return false }
        let lengthMatches = length != nil && length == expected.length
        let advanced = caret == expected.caret
        if origin.selectedLength > 0 && !advanced { return false }
        guard lengthMatches || advanced else { return false }
        if let insertedRange {
            return insertedRange.split(whereSeparator: \.isWhitespace) == words
        }
        // Some editors only expose one measurement. Reject conflicting signals.
        return (caret == nil || advanced) && (origin.length == nil || length == nil || lengthMatches)
    }
}

/// What Enter Sends does once the text is in.
public enum ReturnPlan: Equatable {
    case sendNow
    /// The app doesn't report its contents, so allow it a short fixed pause.
    case sendAfterPause
    /// The field reports its contents and the text isn't there. Sending would send something else.
    case skip

    public static func after(shows: Bool?) -> ReturnPlan {
        switch shows {
        case true: .sendNow
        case false: .skip
        case nil: .sendAfterPause
        }
    }
}
