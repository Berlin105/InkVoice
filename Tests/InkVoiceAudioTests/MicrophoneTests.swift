import AVFoundation
import Testing
@testable import InkVoiceApp

@Test @MainActor func inputRateChangesKeepSixteenKilohertzOutput() throws {
    let mic = Microphone()
    var output = [Float]()
    let rates = [48000, 44100, 16000, 48000, 48000]
    for (index, rate) in rates.enumerated() {
        let signal = [Float](repeating: 0.25, count: rate / 10)
        for offset in stride(from: 0, to: signal.count, by: 1024) {
            let samples = Array(signal[offset..<min(offset + 1024, signal.count)])
            output += try mic.convert(.init(samples: samples, rate: Double(rate), sourceID: UInt64(index)))
        }
    }
    output += try mic.finishConversion()
    #expect(output.count == rates.count * 1600)
    #expect(output.allSatisfy { $0.isFinite })
    #expect(output.filter { $0 > 0.2 }.count > 7900)
    #expect(try mic.finishConversion().isEmpty)
    mic.stop()
    mic.stop()
}

@Test @MainActor func invalidInputDoesNotStartConversion() throws {
    let mic = Microphone()
    #expect(try mic.convert(.init(samples: [], rate: 48000, sourceID: 1)).isEmpty)
    for rate in [0.0, -1.0, .nan, .infinity] {
        #expect(throws: (any Error).self) {
            _ = try mic.convert(.init(samples: [0.25], rate: rate, sourceID: 1))
        }
    }
}

@Test @MainActor func inputChangeReplacesOnlyTheActiveEngine() async throws {
    var engines = [AVAudioEngine]()
    var stopped = [UInt64]()
    let mic = Microphone { engine, output, source in
        engines.append(engine)
        output.yield(.init(samples: [0.25], rate: 48000, sourceID: source))
        return { stopped.append(source) }
    }
    let stream = try mic.start()
    let first = try #require(engines.first)
    let center = NotificationCenter.default
    center.post(name: .AVAudioEngineConfigurationChange, object: first)
    center.post(name: .AVAudioEngineConfigurationChange, object: first)
    for _ in 0..<100 where engines.count == 1 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(engines.count == 2)
    #expect(stopped == [1])
    center.post(name: .AVAudioEngineConfigurationChange, object: engines.last)
    mic.stop()
    await Task.yield()
    var sources = [UInt64]()
    for await chunk in stream { sources.append(chunk.sourceID) }
    #expect(sources == [1, 2])
    #expect(stopped == [1, 2])
    #expect(engines.count == 2)
    #expect(!mic.inputFailed)
}

@Test @MainActor func unavailableReplacementClosesTheStream() async throws {
    var initial: AVAudioEngine?
    let mic = Microphone { engine, _, source in
        guard source == 1 else { throw CancellationError() }
        initial = engine
        return {}
    }
    let stream = try mic.start()
    NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: initial)
    for _ in 0..<100 where !mic.inputFailed { try await Task.sleep(for: .milliseconds(5)) }
    #expect(mic.inputFailed)
    mic.stop()
    var iterator = stream.makeAsyncIterator()
    let chunk = await iterator.next()
    #expect(chunk == nil)
}
