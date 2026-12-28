/// Unsent segments stay in memory until copied, delivered or discarded.
public struct Recovery {
    public internal(set) var segments: [String] = []
    public private(set) var insertionSuspended = false
    public var isEmpty: Bool { segments.isEmpty }
    public var text: String { segments.joined(separator: " ") }

    public init() {}

    public mutating func beginSession() {
        insertionSuspended = false
    }

    public mutating func retain(_ text: String) {
        insertionSuspended = true
        if !text.isEmpty { segments.append(text) }
    }

    public mutating func copy(using write: (String) -> Bool) -> Bool {
        guard !isEmpty, write(text) else { return false }
        segments.removeAll()
        return true
    }
}
