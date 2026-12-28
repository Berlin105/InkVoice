import AppKit
import InkVoiceCore

enum Shortcut: String, CaseIterable {
    case rightCommand, leftOption, leftControl, rightOption

    var title: String {
        switch self {
        case .rightCommand: "Right Command"
        case .leftOption: "Left Option"
        case .leftControl: "Left Control"
        case .rightOption: "Right Option"
        }
    }

    var keyCode: UInt16 {
        switch self {
        case .rightCommand: 54
        case .leftOption: 58
        case .leftControl: 59
        case .rightOption: 61
        }
    }

    var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightCommand: .command
        case .leftOption, .rightOption: .option
        case .leftControl: .control
        }
    }

    private static let defaultsKey = "ShortcutKeys"

    static func saved(in defaults: UserDefaults = .standard) -> Set<Shortcut> {
        let keys = (defaults.stringArray(forKey: defaultsKey) ?? []).compactMap(Shortcut.init)
        return keys.isEmpty ? [.rightCommand] : Set(keys)
    }

    static func save(_ keys: Set<Shortcut>, in defaults: UserDefaults = .standard) {
        defaults.set(keys.map(\.rawValue), forKey: defaultsKey)
    }
}

struct ShortcutTracker {
    private var armed: Shortcut?
    private var tap = CommandTap()
    private var chord = false
    private var lastCommit: TimeInterval?

    enum Action { case toggle, insert }

    mutating func cancel() {
        armed = nil
        tap.cancel()
    }

    // A mouse-down cancels a held modifier, but the click may be the second insert.
    mutating func insertTap(at time: TimeInterval) -> Action {
        if let at = lastCommit, (0..<0.6).contains(time - at) {
            lastCommit = nil
            return .toggle
        }
        lastCommit = time
        return .insert
    }

    mutating func flagsChanged(code: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval,
                               enabled: Set<Shortcut>, live: Bool, insertOnTap: Bool) -> Action? {
        let held = flags.intersection([.command, .control, .option, .shift, .function])
        // The two Option keys share one flag. Suppress overlapping presses
        // until all modifiers are released, including disabled shortcuts.
        if !held.isEmpty {
            guard !chord, armed == nil, let key = Shortcut.allCases.first(where: { $0.keyCode == code }),
                  enabled.contains(key), held == key.flag else {
                cancel()
                chord = true
                return nil
            }
            armed = key
            _ = tap.modifier(down: true, otherModifiers: false, at: time)
            return nil
        }
        chord = false
        guard let key = armed, key.keyCode == code, enabled.contains(key),
              tap.modifier(down: false, otherModifiers: false, at: time) else {
            cancel()
            return nil
        }
        armed = nil
        if live && insertOnTap { return insertTap(at: time) }
        lastCommit = nil
        return .toggle
    }
}
