import AVFoundation
import Foundation
import InkVoiceCore
import LocalSpeech

func load(_ url: URL) throws -> [Float] {
    let audio = try AVAudioFile(forReading: url)
    guard audio.length > 0, audio.length <= 16000 * 120,
          audio.processingFormat.sampleRate == 16000, audio.processingFormat.channelCount == 1,
          let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: UInt32(audio.length))
    else { throw SpeechFailure.invalidAudio }
    try audio.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

// Keep paths, terms and transcripts out of output, including error messages.
func evaluate(_ args: [String]) throws {
    let entries = try Vocabulary.entries(fromJSON: Data(contentsOf: URL(fileURLWithPath: args[1])))
    let vocabulary = Vocabulary(entries)
    let engine = try Recognizer(model: URL(fileURLWithPath: args[0]))
    var rawErrors = 0, fixedErrors = 0, words = 0, changedClips = 0
    for path in args.dropFirst(2) {
        let url = URL(fileURLWithPath: path)
        let raw = try engine.recognize(load(url))
        let fixed = vocabulary.apply(to: raw)
        if fixed != raw { changedClips += 1 }
        let reference = url.deletingPathExtension().appendingPathExtension("txt")
        if FileManager.default.fileExists(atPath: reference.path) {
            let ref = try String(contentsOf: reference, encoding: .utf8)
            let before = WordErrorScore.compare(reference: ref, hypothesis: raw)
            rawErrors += before.wordErrors
            fixedErrors += WordErrorScore.compare(reference: ref, hypothesis: fixed).wordErrors
            words += before.referenceWords
        }
    }
    print("Entries: \(entries.count), conflicts: \(vocabulary.conflicts.count), clips changed: \(changedClips)")
    if words > 0 { print("Word errors: \(rawErrors) before, \(fixedErrors) after, \(words) reference words") }
}

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 3 else { print("Usage: inkvoice-vocab MODEL.bin VOCAB.json CLIP.wav ..."); exit(2) }
do { try evaluate(args) }
catch { print("Check the local model, dictionary and audio inputs."); exit(1) }
