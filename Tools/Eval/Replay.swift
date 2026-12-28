import AVFoundation
import InkVoiceCore
import LocalSpeech

/// Replay two phrases with a silence boundary, then stop during the next
/// utterance. This exercises the capture path without opening a microphone.
func replay() throws {
    let root = URL(fileURLWithPath: ".local", isDirectory: true)
    let stream = try Stream(vad: root.appendingPathComponent("models/ggml-silero-v6.2.0.bin"))
    let engine = try Recognizer(model: root.appendingPathComponent("models/ggml-parakeet-tdt-0.6b-v3-q8_0.bin"))
    let clips = ["everyday", "pause"]
    var finals = [String]()
    var previews = 0
    var ended = 0
    func handle(_ events: [Session.Event]) throws {
        for event in events {
            switch event {
            case .began: break
            case .preview(let samples):
                if !(try engine.recognize(samples)).isEmpty { previews += 1 }
            case .finalize(let samples): finals.append(try engine.recognize(samples))
            case .ended: ended += 1
            }
        }
    }
    func play(_ samples: [Float]) throws {
        for start in stride(from: 0, to: samples.count, by: 781) {
            try handle(stream.feed(Array(samples[start..<min(start + 781, samples.count)])))
        }
    }
    try play(Array(repeating: 0, count: 64000))
    guard previews == 0, finals.isEmpty else { throw SpeechFailure.decode }
    for (index, key) in clips.enumerated() {
        let file = try AVAudioFile(forReading: root.appendingPathComponent("comparison/" + key + ".wav"))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))
        else { throw SpeechFailure.invalidAudio }
        try file.read(into: buffer)
        try play(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))))
        if index == 0 { try play(Array(repeating: 0, count: 40000)) }
        else { try handle(stream.finish()) }
        guard finals.count == index + 1 else { throw SpeechFailure.decode }
        let ref = try String(contentsOf: root.appendingPathComponent("comparison/" + key + ".txt"),
                             encoding: .utf8)
        let score = WordErrorScore.compare(reference: ref, hypothesis: finals[index])
        print("Segment", index + 1, "word errors", score.wordErrors)
        guard score.wordErrors == 0 else { throw SpeechFailure.decode }
    }
    guard ended == 1, previews > 0 else { throw SpeechFailure.decode }
    print("Replay passed with", previews, "nonempty previews, two ordered finals and one stop.")
}
