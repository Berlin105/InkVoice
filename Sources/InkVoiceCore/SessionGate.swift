/// The conditions that decide when InkVoice may act, kept apart from the app so they can be tested.
/// `idle` means no decode is running, no segment is queued and no result is pending.
public struct SessionGate: Equatable {
    public var live = false
    /// A session is starting or finishing.
    public var busy = false
    public var closed = false
    public var decoding = false
    public var queued = false
    public var pendingResults = 0
    public var paused = false
    public var hasUnsent = false
    public var hasHeldField = false
    public var hasLastField = false

    public init() {}

    private var idle: Bool { !closed && !decoding && !queued && pendingResults == 0 }

    /// After dictation ended while text was held: insert it when the same field is focused again.
    public var mayInsertHeldAfterEnd: Bool { !live && !busy && idle && hasUnsent && hasHeldField }

    /// While listening and paused: insert held text when an editable field gains focus.
    public var mayResumePaused: Bool { paused && live && idle && hasLastField }
}

/// Whether Return may be sent after Enter Sends stopped dictation.
public enum ReturnGate {
    public enum Verdict: Equatable {
        case send
        /// Unsent text is the reason, so the user must be told.
        case blockedByUnsent
        case skip
    }

    public static func check(hasProblem: Bool, hasUnsent: Bool, closed: Bool, quitting: Bool,
                             targetIsFront: Bool) -> Verdict {
        if hasProblem || closed || quitting || !targetIsFront { return hasUnsent && !hasProblem ? .blockedByUnsent : .skip }
        return hasUnsent ? .blockedByUnsent : .send
    }
}

/// The setup confirmation must not interrupt dictation or a pending send.
public func mayConfirmSetup(live: Bool, busy: Bool, sending: Bool, sendPending: Bool,
                            microphoneAllowed: Bool, typingAllowed: Bool) -> Bool {
    !live && !busy && !sending && !sendPending && microphoneAllowed && typingAllowed
}
