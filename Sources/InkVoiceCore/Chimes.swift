import Foundation

/// Three short "hmm" sounds made from scratch, so the app ships no audio files.
public enum Chimes {
    public static let rate = 44_100.0

    /// Rising "hmm": dictation started.
    public static func start() -> [Float] { hmm([(100, 135, 0.13)]) }

    /// Short, quiet "hmm": text was inserted. It repeats with every phrase, so it stays unobtrusive.
    public static func insert() -> [Float] { hmm([(120, 115, 0.07)], level: 0.5) }

    /// Falling "hmm": Return was sent.
    public static func send() -> [Float] { hmm([(150, 100, 0.16)]) }

    /// Low "hmm" syllables. Each is (start Hz, end Hz, seconds).
    static func hmm(_ syllables: [(Double, Double, Double)], level: Float = 1) -> [Float] {
        var out = [Float]()
        for (from, to, length) in syllables {
            out += voice(from: from, to: to, seconds: length)
            out += [Float](repeating: 0, count: Int(rate * 0.025))
        }
        return normalized(out, peak: 0.6 * level)
    }

    /// 16-bit mono WAV, ready for NSSound.
    public static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
        for sample in samples { put(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }

    /// A buzzing voice source shaped by two resonances, like a closed-mouth vowel.
    private static func voice(from: Double, to: Double, seconds: Double) -> [Float] {
        let count = Int(rate * seconds)
        var phase = 0.0
        var filters = [Resonance(hz: 520, q: 6), Resonance(hz: 1250, q: 8)]
        return (0..<count).map { i in
            let progress = Double(i) / Double(count)
            let vibrato = 1 + 0.02 * sin(2 * .pi * 7 * Double(i) / rate)
            phase += (from + (to - from) * progress) * vibrato / rate
            phase -= phase.rounded(.down)
            let source = 2 * phase - 1
            let envelope = sin(.pi * min(1, progress * 1.15)) // soft start, soft end
            let shaped = filters.indices.reduce(0.0) { $0 + filters[$1].process(source) }
            return Float(shaped * envelope)
        }
    }

    private struct Resonance {
        private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        private let b0: Double, a1: Double, a2: Double

        init(hz: Double, q: Double) {
            let w = 2 * Double.pi * hz / Chimes.rate
            let alpha = sin(w) / (2 * q)
            let a0 = 1 + alpha
            b0 = alpha / a0
            a1 = -2 * cos(w) / a0
            a2 = (1 - alpha) / a0
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x - b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private static func normalized(_ samples: [Float], peak: Float) -> [Float] {
        let top = samples.map(abs).max() ?? 0
        guard top > 0 else { return samples }
        return samples.map { $0 / top * peak }
    }
}
