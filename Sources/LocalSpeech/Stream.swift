import Foundation
import InkVoiceCore

/// Shared by the microphone and the synthetic replay check.
public final class Stream {
    private let detector: VoiceDetector
    private var session: Session
    private var tail = [Float]()

    public var hearingSpeech: Bool { session.hearingSpeech }

    public init(vad: URL, pause: Double = 2, timeout: Double = 60) throws {
        detector = try VoiceDetector(model: vad)
        session = Session(pauseSeconds: pause, timeoutSeconds: timeout)
    }

    public func feed(_ pcm: [Float]) throws -> [Session.Event] {
        var events = [Session.Event]()
        tail += pcm
        var offset = 0
        while offset + 512 <= tail.count && session.listening {
            let frame = Array(tail[offset..<(offset + 512)])
            let speech = try detector.detectsSpeech(frame)
            events += session.receive(frame, speech: speech)
            offset += 512
        }
        tail.removeFirst(offset)
        return events
    }

    public func typed() { session.typed() }

    /// Close the segment being spoken without ending the session.
    /// A partial detector frame stays buffered for the next feed or finish.
    public func commit() -> [Session.Event] { session.commit() }

    public func finish() throws -> [Session.Event] {
        var events = [Session.Event]()
        if !tail.isEmpty && session.listening {
            events = try feed(Array(repeating: 0, count: 512 - tail.count))
        }
        return events + session.stop()
    }
}
