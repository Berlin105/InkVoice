/// The caret is the start of the selected range. All positions use UTF-16.
public struct FieldState: Equatable, Sendable {
    public let caret: Int
    public let length: Int?

    public let selectedLength: Int
    public var selectionEnd: Int { caret + selectedLength }
    // Compare successive snapshots without retaining the editor's selected text.
    private let selectionFingerprint: Int?

    public init(caret: Int, length: Int?, selectedText: String = "") {
        selectedLength = selectedText.utf16.count
        selectionFingerprint = selectedText.isEmpty ? nil : selectedText.hashValue
        self.caret = caret
        self.length = length
    }

    /// Some web editors expose the range but omit the selected string.
    public init(caret: Int, length: Int?, reportedSelectionLength: Int) {
        self.caret = caret
        self.length = length
        selectedLength = reportedSelectionLength
        selectionFingerprint = nil
    }

    public func inserting(_ text: String) -> Self {
        let size = text.utf16.count
        return Self(caret: caret + size, length: length.map { $0 - selectedLength + size })
    }

    /// Speech can resume before the previous segment is inserted. Move a caret
    /// recorded in that window past our own text. Leave any other caret alone.
    public func following(_ text: String, insertedAt origin: Self) -> Self {
        self == origin ? inserting(text) : self
    }
}
