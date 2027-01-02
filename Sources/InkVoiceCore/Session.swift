import Foundation

/// The clock is the number of captured 16 kHz samples. No wall-clock sleeps
/// or recognition callbacks are needed to decide when to close a segment.
public struct Session {
    public enum Event: Equatable {
        case began
        case preview([Float])
        case finalize([Float])
        case ended
    }
    private let pause: Int
    private let timeout: Int
    // Long speech closes at the next short breath, or at a hard cap without one.
    private static let longSpeech = 16000 * 45
    private static let breath = 8000
    private static let maximum = 16000 * 120
    private var silence = 0
    private var lead: [Float] = []
    private var pending: [Float] = []
    private var lastPreview = 0
    public private(set) var listening = true

    /// Smooth brief gaps between syllables without changing the phrase boundary.
    public var hearingSpeech: Bool { !pending.isEmpty && silence < 2_560 } // 160 ms at 16 kHz

    public init(pauseSeconds: Double = 2, timeoutSeconds: Double = 60) {
        precondition((0.5...5).contains(pauseSeconds) && (5...600).contains(timeoutSeconds))
        pause = Int(16000 * pauseSeconds)
        timeout = Int(16000 * timeoutSeconds)
    }

    /// Supply small frames, e.g. Silero's 512 samples. Keep pre-roll to avoid
    /// clipping soft onsets and trim trailing silence before recognition.
    public mutating func receive(_ frame: [Float], speech: Bool) -> [Event] {
        guard listening, !frame.isEmpty else { return [] }
        var events: [Event] = []
        silence = speech ? 0 : silence + frame.count
        if pending.isEmpty && !speech {
            lead += frame
            if lead.count > 4800 { lead.removeFirst(lead.count - 4800) }
        } else {
            if pending.isEmpty {
                events.append(.began)
                pending = lead
                lead = []
            }
            pending += frame
            if silence >= pause || pending.count >= Self.maximum
                || (pending.count >= Self.longSpeech && silence >= Self.breath) {
                events.append(flush())
            } else if speech && pending.count - lastPreview >= 11200 {
                events.append(.preview(pending))
                lastPreview = pending.count
            }
        }
        if silence >= timeout { events += stop() }
        return events
    }

    public mutating func stop() -> [Event] {
        guard listening else { return [] }
        listening = false
        lead = []
        if pending.isEmpty { return [.ended] }
        return [flush(), .ended]
    }

    /// Keyboard activity keeps the listening session alive between phrases.
    public mutating func typed() { if pending.isEmpty { silence = 0 } }

    /// Close the current segment now and keep listening.
    public mutating func commit() -> [Event] {
        listening && !pending.isEmpty ? [flush()] : []
    }

    private mutating func flush() -> Event {
        let trailing = max(0, silence - 4000)
        let captured = pending.dropLast(trailing)
        // Unused silence becomes pre-roll in case speech resumes immediately.
        if listening { lead = Array(pending.suffix(min(trailing, 4800))) }
        pending = []
        lastPreview = 0
        return .finalize(Array(captured))
    }
}

public enum FinalReading: Equatable {
    case phrase(String), noise, failure(String)

    public init(_ decoded: String?, preview: String) {
        guard let decoded else { self = .failure(preview); return }
        if !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .phrase(decoded)
        } else {
            self = preview.isEmpty ? .noise : .failure(preview)
        }
    }
}

/// A modifier used with another key or a mouse click is never a toggle.
/// A key held longer than `maxHold` is not a tap either.
public struct CommandTap {
    public static let maxHold: TimeInterval = 1
    private var armedAt: TimeInterval?
    public init() {}
    public mutating func cancel() { armedAt = nil }
    public mutating func modifier(down: Bool, otherModifiers: Bool,
                                  at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        let trigger = !down && !otherModifiers && armedAt.map { (0...Self.maxHold).contains(time - $0) } == true
        armedAt = down && !otherModifiers ? time : nil
        return trigger
    }
}
