/// One recording and its outstanding deliveries. Only text held before an
/// insertion attempt can resume. Once idle, keep it tied to its last field.
public struct SessionMachine<Field: Equatable> {
    public enum Phase { case idle, preparing, listening, finishing }
    public enum Route { case insert, hold, recover }

    public private(set) var phase = Phase.idle
    public private(set) var closed = false
    public private(set) var cancelled = false
    public private(set) var recovery = Recovery()
    private var destination: Field?
    private var heldField: Field?
    private var heldCount = 0

    public init() {}

    public var paused: Bool {
        heldCount > 0 && (phase == .idle || (destination != nil && destination == heldField))
    }
    public var live: Bool { phase == .listening }

    public mutating func begin() {
        guard phase == .idle else { return }
        destination = nil
        recovery.beginSession()
        closed = false
        cancelled = false
        phase = .preparing
    }

    public mutating func listen() {
        if phase == .preparing { phase = .listening }
    }

    public mutating func stop() {
        if phase != .idle { phase = .finishing }
    }

    public mutating func finish() {
        phase = .idle
        destination = nil
    }

    /// Explicit cancellation also rejects results already being decoded.
    public mutating func close() {
        cancelled = true
        recovery = Recovery()
        interrupt()
    }

    /// Sleep and lock stop delivery without discarding the current phrase.
    public mutating func interrupt() {
        closed = true
        cancelResume()
        stop()
    }

    public mutating func cancelResume() {
        destination = nil
        heldField = nil
        heldCount = 0
    }

    /// Called in finalization order, with the field captured at speech onset.
    public mutating func route(onset: Field?, focused: Field?) -> Route {
        guard !closed, phase != .idle, !recovery.insertionSuspended else { return .recover }
        if let focused {
            // Only a backlog from this recording may follow a change of focus.
            if paused { heldField = focused }
            destination = focused
            return .insert
        }
        if !paused, let onset { destination = onset }
        return destination == nil ? .recover : .hold
    }

    public mutating func hold(_ text: String) {
        guard !closed, !text.isEmpty, let destination else { return }
        // An older suffix for a different field becomes manual recovery.
        if heldField != destination { heldCount = 0 }
        heldField = destination
        recovery.segments.append(text)
        heldCount += 1
    }

    /// Remove the held suffix before awaiting an editor response. A rejected
    /// or uncertain delivery goes back through retain(), never through hold().
    public mutating func takeHeld(focused: Field?, working: Bool, withFinalPhrase: Bool = false) -> String? {
        guard paused, !closed, !working, let focused,
              live || ((phase == .idle || withFinalPhrase) && focused == heldField) else { return nil }
        if live { destination = focused }
        let text = recovery.segments.suffix(heldCount).joined(separator: " ")
        recovery.segments.removeLast(heldCount)
        heldCount = 0
        self.heldField = nil
        return text
    }

    public mutating func retain(_ text: String) {
        guard !cancelled else { return }
        cancelResume()
        recovery.retain(text)
    }

    public mutating func copy(using write: (String) -> Bool) -> Bool {
        guard recovery.copy(using: write) else { return false }
        heldCount = 0
        heldField = nil
        if phase == .idle { destination = nil }
        return true
    }

    public mutating func discard() {
        guard phase == .idle else { return }
        cancelResume()
        recovery = Recovery()
    }
}
