import AppKit

/// Keep all representations of each clipboard item in memory for one paste.
/// Abort before changing the board if a promised representation isn't available.
@MainActor
public struct TemporaryPaste {
    private let board: NSPasteboard
    private let original: [NSPasteboardItem]
    private let generation: Int

    public init?(_ text: String, on board: NSPasteboard) {
        let version = board.changeCount
        guard !text.isEmpty, let items = board.pasteboardItems else { return nil }
        var saved: [NSPasteboardItem] = []
        for item in items {
            let copy = NSPasteboardItem()
            guard !item.types.isEmpty else { return nil }
            for type in item.types {
                guard let data = item.data(forType: type),
                      copy.setData(data, forType: type) else { return nil }
            }
            saved.append(copy)
        }
        let replacement = NSPasteboardItem()
        guard replacement.setString(text, forType: .string),
              replacement.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              board.changeCount == version else { return nil }
        let cleared = board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([replacement]) else {
            if board.changeCount == cleared, !saved.isEmpty { board.writeObjects(saved) }
            return nil
        }
        self.board = board
        original = saved
        generation = board.changeCount
    }

    public var isCurrent: Bool { board.changeCount == generation }

    @discardableResult
    public func restore() -> Bool {
        // Never overwrite something the user copied while the paste was in flight.
        guard isCurrent else { return true }
        board.prepareForNewContents(with: .currentHostOnly)
        return original.isEmpty || board.writeObjects(original)
    }
}
