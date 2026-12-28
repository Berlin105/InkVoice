import AppKit
import InkVoiceCore

@MainActor
final class DictationSounds {
    enum Cue { case start, insert, send }
    private let sounds: [Cue: NSSound] = [
        .start: NSSound(data: Chimes.wav(Chimes.start())),
        .insert: NSSound(data: Chimes.wav(Chimes.insert())),
        .send: NSSound(data: Chimes.wav(Chimes.send()))
    ].compactMapValues { $0 }
    private var silentUntil = ContinuousClock.now

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "Sounds") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "Sounds")
            if !newValue {
                for sound in sounds.values { sound.stop() }
                silentUntil = .now
            }
        }
    }

    func play(_ cue: Cue) {
        guard enabled, let sound = sounds[cue] else { return }
        sound.stop()
        if sound.play() {
            silentUntil = .now.advanced(by: .seconds(sound.duration + 0.15))
        }
    }

    // Keep the detector clock running without feeding the cue back into dictation.
    func filter(_ samples: [Float]) -> [Float] {
        .now < silentUntil ? Array(repeating: 0, count: samples.count) : samples
    }
}
