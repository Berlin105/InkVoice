import Foundation
import InkVoiceCore

struct Report: Encodable {
    let normalization = "lowercase; punctuation separates words; apostrophes retained"
    let score: WordErrorScore
    let wordErrorRate: Double?
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: inkvoice-bench REFERENCE.txt HYPOTHESIS.txt\nReads local UTF-8 files; emits scores only, never transcript content.\n".utf8))
    exit(2)
}
do {
    let reference = try String(contentsOfFile: arguments[0], encoding: .utf8)
    let hypothesis = try String(contentsOfFile: arguments[1], encoding: .utf8)
    let score = WordErrorScore.compare(reference: reference, hypothesis: hypothesis)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(Report(score: score, wordErrorRate: score.wordErrorRate))
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
} catch {
    // Avoid echoing file paths or text from private benchmark material.
    FileHandle.standardError.write(Data("Unable to read UTF-8 input files or encode score.\n".utf8))
    exit(1)
}
