import Foundation

/// The recognizer capitalizes every phrase as if it began a sentence. When a phrase lands in
/// the middle of one, match the surrounding text instead.
public enum SentenceCase {
    private static let lineBreaks: Set<Character> = ["\n", "\r", "\u{2028}", "\u{2029}"]
    private static let closers: Set<Character> = ["\"", "'", ")", "]", "}", "”", "’", "»"]
    private static let blanks: Set<Character> = [" ", "\t", "\u{00A0}"]

    /// Whether a phrase inserted straight after `left` starts a sentence: at the start of the field
    /// or a line, after a list marker, or after `.`, `?` or `!`. Nil when `left` is too short to tell.
    public static func startsSentence(after left: String, reachedStart: Bool) -> Bool? {
        var text = Substring(left)
        while let last = text.last, blanks.contains(last) { text = text.dropLast() }
        guard let last = text.last else { return reachedStart ? true : nil }
        if lineBreaks.contains(last) { return true }
        let afterBreak = text.lastIndex(where: { lineBreaks.contains($0) }).map { text.index(after: $0) }
        let line = afterBreak.map { text[$0...] } ?? text
        if (afterBreak != nil || reachedStart) && isListMarker(line.trimmingCharacters(in: .whitespaces)) { return true }
        var end = text
        while let tail = end.last, closers.contains(tail) { end = end.dropLast() }
        return end.last.map { ".?!…".contains($0) } ?? false
    }

    private static func isListMarker(_ line: String) -> Bool {
        if ["-", "*", "•", ">", "–"].contains(line) { return true }
        if !line.isEmpty, line.allSatisfy({ $0 == "#" }), line.count <= 6 { return true }
        return false
    }

    /// Lowercase the phrase's first letter, unless that word must stay capitalized.
    public static func lowercasingFirstWord(of text: String, keepsCapital: (String) -> Bool = { _ in false }) -> String {
        guard let first = text.first, first.isUppercase, first.isLetter else { return text }
        let word = String(text.prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" || $0 == "-" })
        if word == "I" || word.hasPrefix("I'") || word.hasPrefix("I’") { return text }
        if word.dropFirst().contains(where: \.isUppercase) { return text }
        if keepsCapital(word) { return text }
        return first.lowercased() + text.dropFirst()
    }

    /// Drop the final period when the phrase joins a sentence that carries on in lowercase.
    public static func droppingFinalPeriod(of text: String, before right: String) -> String {
        guard text.hasSuffix("."), !text.hasSuffix(".."), !text.hasSuffix("…") else { return text }
        guard let next = right.first(where: { !blanks.contains($0) }), next.isLetter, next.isLowercase
        else { return text }
        return String(text.dropLast())
    }
}
