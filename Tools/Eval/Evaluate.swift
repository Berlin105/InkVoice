import AVFoundation
import Foundation
import InkVoiceCore
import LocalSpeech
import Speech

struct Measurement: Encodable {
    let clip: Int
    let pass: Int
    let audioSeconds: Double
    let decodeSeconds: Double
    let score: WordErrorScore
    let exact: Bool
}

@available(macOS 26, *)
func apple(_ file: URL) async throws -> String {
    let module = SpeechTranscriber(locale: Locale(identifier: "en-US"), preset: .transcription)
    guard await AssetInventory.status(forModules: [module]) == .installed else {
        throw SpeechFailure.load
    }
    let analyzer = SpeechAnalyzer(modules: [module])
    let output = Task {
        var text = ""
        for try await result in module.results where result.isFinal {
            text += String(result.text.characters)
        }
        return text
    }
    defer { output.cancel() }
    try await analyzer.start(inputAudioFile: AVAudioFile(forReading: file), finishAfterFile: true)
    return try await output.value.trimmingCharacters(in: .whitespacesAndNewlines)
}

@main
struct Evaluate {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("Evaluation failed. Check local model, assets and PCM inputs.\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--replay"] {
            try replay()
            return
        }
        if args == ["--install-apple"], #available(macOS 26, *) {
            let module = SpeechTranscriber(locale: Locale(identifier: "en-US"), preset: .transcription)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            print(await AssetInventory.status(forModules: [module]))
            return
        }
        guard args.count >= 2 else {
            print("Usage: inkvoice-eval MODEL.bin|apple CLIP.wav ... (pair each WAV with a .txt reference)")
            exit(2)
        }
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        let start = now()
        let engine = args[0] == "apple" ? nil : try Recognizer(model: URL(fileURLWithPath: args[0]))
        let load = now() - start
        var rows: [Measurement] = []
        for pass in 1...2 {
            for (index, path) in args.dropFirst().enumerated() {
                let url = URL(fileURLWithPath: path)
                let ref = try String(contentsOf: url.deletingPathExtension().appendingPathExtension("txt"),
                                     encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                let audio = try AVAudioFile(forReading: url)
                let format = audio.processingFormat
                guard format.sampleRate == 16000, format.channelCount == 1,
                      audio.length > 0, audio.length <= 16000 * 120,
                      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(audio.length))
                else { throw SpeechFailure.invalidAudio }
                try audio.read(into: buffer)
                guard let channel = buffer.floatChannelData, buffer.frameLength == audio.length else {
                    throw SpeechFailure.invalidAudio
                }
                let samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
                let t = now()
                let result: String
                if let engine { result = try engine.recognize(samples) }
                else if #available(macOS 26, *) { result = try await apple(url) }
                else { throw SpeechFailure.load }
                rows.append(Measurement(clip: index, pass: pass, audioSeconds: Double(samples.count) / 16000,
                                        decodeSeconds: now() - t,
                                        score: .compare(reference: ref, hypothesis: result), exact: result == ref))
            }
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        struct Report: Encodable {
            let loadSeconds: Double
            let peakRSSBytes: Int
            let measurements: [Measurement]
        }
        let report = Report(loadSeconds: load, peakRSSBytes: usage.ru_maxrss, measurements: rows)
        FileHandle.standardOutput.write(try JSONEncoder().encode(report))
    }
}
