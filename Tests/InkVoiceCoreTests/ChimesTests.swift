import Testing
@testable import InkVoiceCore

@Suite struct ChimesTests {
    @Test func soundsAreShortAndAudibleWithoutClipping() {
        for sound in [Chimes.start(), Chimes.insert(), Chimes.send()] {
            let peak = sound.map(abs).max() ?? 0
            #expect(sound.count < Int(Chimes.rate * 0.6))
            #expect(peak > 0.25 && peak <= 0.6)
            #expect(sound.allSatisfy { $0.isFinite })
        }
    }

    @Test func repeatedInsertionCueIsShorterAndQuieter() {
        let insertion = Chimes.insert()
        let peak = insertion.map(abs).max() ?? 0
        for cue in [Chimes.start(), Chimes.send()] {
            #expect(insertion.count < cue.count)
            #expect(peak < (cue.map(abs).max() ?? 0))
        }
    }

    @Test func wavHeaderMatchesTheSamples() throws {
        let data = Chimes.wav([0, 0.5, -0.5])
        try #require(data.count == 44 + 6)
        #expect(String(decoding: data.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: data[8..<16], as: UTF8.self) == "WAVEfmt ")
        // Little-endian PCM, one channel, 44,100 Hz.
        #expect(Array(data[20..<28]) == [1, 0, 1, 0, 0x44, 0xac, 0, 0])
        #expect(Array(data[34..<36]) == [16, 0])
        #expect(String(decoding: data[36..<40], as: UTF8.self) == "data")
        #expect(Array(data[40..<44]) == [6, 0, 0, 0])
        #expect(Array(data.suffix(6)) == [0, 0, 0xff, 0x3f, 0x01, 0xc0])
    }
}
