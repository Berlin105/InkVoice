import Foundation
internal import CLocalSpeech

public enum SpeechFailure: Error {
    case load, decode, invalidAudio
}

private let backends: Void = {
    ggml_log_set({ _, _, _ in }, nil)
    whisper_log_set({ _, _, _ in }, nil)
    parakeet_log_set({ _, _, _ in }, nil)
    // Prefer bundled backends when available. Development builds use Homebrew.
    if Bundle.main.bundleURL.pathExtension == "app",
       let bundled = Bundle.main.privateFrameworksPath,
       FileManager.default.fileExists(atPath: bundled + "/libggml-metal.so") {
        ggml_backend_load_all_from_path(bundled)
    } else {
        ggml_backend_load_all_from_path("/opt/homebrew/opt/ggml/libexec")
    }
}()

public final class VoiceDetector {
    private let context: OpaquePointer

    public init(model: URL) throws {
        _ = backends
        var params = whisper_vad_default_context_params()
        params.use_gpu = false
        params.n_threads = 1
        guard let vad = whisper_vad_init_from_file_with_params(model.path, params)
        else { throw SpeechFailure.load }
        context = vad
    }

    deinit { whisper_vad_free(context) }

    public func detectsSpeech(_ samples: [Float]) throws -> Bool {
        guard samples.count == 512,
              whisper_vad_detect_speech_no_reset(context, samples, 512),
              whisper_vad_n_probs(context) > 0,
              let scores = whisper_vad_probs(context)
        else { throw SpeechFailure.decode }
        return scores[0] >= 0.5
    }
}

/// Each instance owns one native context. Confine it to a single serial executor.
public final class Recognizer {
    private let context: OpaquePointer
    private let parakeet: Bool

    public init(model: URL) throws {
        _ = backends
        parakeet = model.lastPathComponent.hasPrefix("ggml-parakeet-")
        let loaded = parakeet
            ? parakeet_init_from_file_with_params(model.path, parakeet_context_default_params())
            : whisper_init_from_file_with_params(model.path, whisper_context_default_params())
        guard let loaded else { throw SpeechFailure.load }
        context = loaded
    }

    deinit {
        if parakeet { parakeet_free(context) } else { whisper_free(context) }
    }

    /// Input must be mono floating point PCM at 16 kHz.
    public func recognize(_ samples: [Float]) throws -> String {
        guard !samples.isEmpty, let count = Int32(exactly: samples.count) else {
            throw SpeechFailure.invalidAudio
        }
        let text: String
        if parakeet {
            var p = parakeet_full_default_params(PARAKEET_SAMPLING_GREEDY)
            p.n_threads = 4
            p.no_context = true
            guard parakeet_full(context, p, samples, count) == 0 else { throw SpeechFailure.decode }
            text = (0..<parakeet_full_n_segments(context)).map {
                String(cString: parakeet_full_get_segment_text(context, $0))
            }.joined()
        } else {
            var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
            p.n_threads = 4
            p.no_context = true
            p.print_progress = false
            p.print_realtime = false
            p.print_timestamps = false
            p.temperature_inc = 0
            p.greedy.best_of = 1
            let status = "en".withCString { language in
                p.language = language
                return whisper_full(context, p, samples, count)
            }
            guard status == 0 else { throw SpeechFailure.decode }
            text = (0..<whisper_full_n_segments(context)).map {
                String(cString: whisper_full_get_segment_text(context, $0))
            }.joined()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
