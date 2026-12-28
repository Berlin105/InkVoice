import AVFoundation
import LocalSpeech

/// The tap copies the first input channel only. All resampling, detection
/// and recognition happen away from the real-time audio callback.
@MainActor
final class Microphone {
    struct Chunk: Sendable {
        let samples: [Float]
        let rate: Double
        let sourceID: UInt64
    }

    typealias Connect = @MainActor (AVAudioEngine, AsyncStream<Chunk>.Continuation, UInt64) throws -> () -> Void
    private let connect: Connect
    private var disconnect: (() -> Void)?
    private var engine: AVAudioEngine?
    private var output: AsyncStream<Chunk>.Continuation?
    private var observer: (any NSObjectProtocol)?
    private(set) var inputFailed = false
    private var converter: AVAudioConverter?
    private var converterSource: UInt64?
    private var sourceID: UInt64 = 0
    private let pcm = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!

    init(connect: @escaping Connect = Microphone.connectInput) {
        self.connect = connect
    }

    func start() throws -> AsyncStream<Chunk> {
        guard output == nil else { throw SpeechFailure.invalidAudio }
        inputFailed = false
        converter = nil
        let (frames, continuation) = AsyncStream<Chunk>.makeStream()
        output = continuation
        do { try attach(continuation) }
        catch { stop(); throw error }
        return frames
    }

    private func detach() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine = nil
        disconnect?()
        disconnect = nil
    }

    private func restart() {
        guard let output else { return }
        detach()
        do { try attach(output) }
        catch {
            inputFailed = true
            stop()
        }
    }

    private func attach(_ continuation: AsyncStream<Chunk>.Continuation) throws {
        let engine = AVAudioEngine()
        self.engine = engine
        // Leave the notification callback before stopping or replacing an engine.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self, weak engine] _ in
            Task { @MainActor in
                guard let self, let engine, self.engine === engine else { return }
                self.restart()
            }
        }
        sourceID += 1
        disconnect = try connect(engine, continuation, sourceID)
    }

    private static func connectInput(_ engine: AVAudioEngine,
                                     _ continuation: AsyncStream<Chunk>.Continuation,
                                     _ source: UInt64) throws -> () -> Void {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved
        else { throw SpeechFailure.invalidAudio }
        let rate = format.sampleRate
        // @Sendable keeps this closure off the main actor. It runs on the audio thread.
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            guard let channel = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
            continuation.yield(Chunk(samples: samples, rate: rate, sourceID: source))
        }
        do { try engine.start() }
        catch {
            input.removeTap(onBus: 0)
            engine.stop()
            throw error
        }
        return {
            input.removeTap(onBus: 0)
            engine.stop()
        }
    }

    func convert(_ chunk: Chunk) throws -> [Float] {
        let samples = chunk.samples
        guard !samples.isEmpty else { return [] }
        guard chunk.rate.isFinite, chunk.rate >= 1 else { throw SpeechFailure.invalidAudio }
        var result = [Float]()
        if converter?.inputFormat.sampleRate != chunk.rate || converterSource != chunk.sourceID {
            result = try finishConversion()
            converterSource = chunk.sourceID
            converter = AVAudioFormat(standardFormatWithSampleRate: chunk.rate, channels: 1)
                .flatMap { AVAudioConverter(from: $0, to: pcm) }
        }
        guard let converter else { throw SpeechFailure.invalidAudio }
        let source = converter.inputFormat
        let capacity = ceil(Double(samples.count) * pcm.sampleRate / source.sampleRate) + 128
        guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: UInt32(samples.count)),
              let converted = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: UInt32(capacity))
        else { throw SpeechFailure.invalidAudio }
        input.frameLength = input.frameCapacity
        input.floatChannelData![0].update(from: samples, count: samples.count)
        var used = false
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, flag in
            if used { flag.pointee = .noDataNow; return nil }
            used = true
            flag.pointee = .haveData
            return input
        }
        guard status != .error else { throw SpeechFailure.invalidAudio }
        result.append(contentsOf: UnsafeBufferPointer(start: converted.floatChannelData![0],
                                                       count: Int(converted.frameLength)))
        return result
    }

    /// The sample-rate converter can retain speech across multiple input buffers.
    /// Drain it before replacing the input or finalizing the recognition stream.
    func finishConversion() throws -> [Float] {
        guard let converter else { return [] }
        self.converter = nil
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: 2048)
        else { throw SpeechFailure.invalidAudio }
        var result = [Float]()
        var error: NSError?
        while true {
            buffer.frameLength = 0
            let status = converter.convert(to: buffer, error: &error) { _, flag in
                flag.pointee = .endOfStream
                return nil
            }
            guard status != .error else { throw SpeechFailure.invalidAudio }
            result.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0],
                                                         count: Int(buffer.frameLength)))
            if status == .endOfStream || buffer.frameLength == 0 { return result }
        }
    }

    func stop() {
        detach()
        output?.finish()
        output = nil
    }
}
