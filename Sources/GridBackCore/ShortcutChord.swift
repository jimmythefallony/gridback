import Foundation

/// A global shortcut stored as a virtual key code plus Carbon modifier bits.
/// Carbon's `RegisterEventHotKey` is what the app uses to register it.
/// `keyLabel` is the text we show (from the keyboard that recorded it).
public struct ShortcutChord: Codable, Equatable, Sendable {
    public static let commandModifier: UInt32 = 256
    public static let shiftModifier: UInt32 = 512
    public static let optionModifier: UInt32 = 2048
    public static let controlModifier: UInt32 = 4096

    /// Virtual key codes that are modifiers themselves, not a shortcut key.
    public static let modifierOnlyKeyCodes: Set<UInt16> = [
        54, 55, 56, 57, 58, 59, 60, 61, 62, 63
    ]

    /// Carbon `kVK_F4`.
    public static let f4KeyCode: UInt16 = 118

    /// F1 through F12. These can be a shortcut with no other key held.
    public static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111
    ]

    public var keyCode: UInt16
    public var carbonModifiers: UInt32
    public var keyLabel: String

    public init(keyCode: UInt16, carbonModifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.keyLabel = keyLabel
    }

    /// Control-Option-G. Avoids the F4 key people associate with the old system grid.
    public static let `default` = ShortcutChord(
        keyCode: 5,
        carbonModifiers: controlModifier | optionModifier,
        keyLabel: "G"
    )

    public var hasRequiredModifier: Bool {
        let required = Self.commandModifier | Self.optionModifier | Self.controlModifier
        return carbonModifiers & required != 0
    }

    /// Control and Option together. VoiceOver uses that pair as its own modifier.
    public var usesControlAndOption: Bool {
        let both = Self.controlModifier | Self.optionModifier
        return carbonModifiers & both == both
    }

    public var isModifierKeyOnly: Bool {
        Self.modifierOnlyKeyCodes.contains(keyCode)
    }

    public var isFunctionKey: Bool {
        Self.functionKeyCodes.contains(keyCode)
    }

    /// F4 with no Control, Option, Command, or Shift.
    public var isBareF4: Bool {
        keyCode == Self.f4KeyCode && carbonModifiers == 0
    }

    public func rejection() -> ShortcutRejection? {
        if isModifierKeyOnly {
            return .modifierKeyOnly
        }
        if !hasRequiredModifier && !(isFunctionKey && carbonModifiers == 0) {
            return .needsModifier
        }
        return nil
    }

    public var displayString: String {
        ShortcutFormatting.display(modifiers: carbonModifiers, keyLabel: keyLabel)
    }

    /// The same shortcut, read as words. VoiceOver uses this instead of the symbols.
    public var spokenString: String {
        ShortcutFormatting.spoken(modifiers: carbonModifiers, keyLabel: keyLabel)
    }
}

/// Why a key combination cannot be saved as the shortcut.
/// This is an `Error` because the recorder returns it from `Result`.
public enum ShortcutRejection: Error, Equatable, Sendable {
    case needsModifier
    case modifierKeyOnly

    /// Shown when a recorded shortcut cannot be kept.
    public var settingsMessage: String {
        switch self {
        case .needsModifier:
            return "Use F1\u{2013}F12 on its own, or include Control, Option, or Command."
        case .modifierKeyOnly:
            return "Press F1\u{2013}F12, or a letter or number with Control, Option, or Command."
        }
    }
}

public enum ShortcutFormatting {
    public static func display(modifiers: UInt32, keyLabel: String) -> String {
        var text = ""
        if modifiers & ShortcutChord.controlModifier != 0 { text += "⌃" }
        if modifiers & ShortcutChord.optionModifier != 0 { text += "⌥" }
        if modifiers & ShortcutChord.shiftModifier != 0 { text += "⇧" }
        if modifiers & ShortcutChord.commandModifier != 0 { text += "⌘" }
        text += keyText(keyLabel)
        return text
    }

    /// Words in the same order as `display`. "Control-Option-G", not the symbol names.
    public static func spoken(modifiers: UInt32, keyLabel: String) -> String {
        var parts: [String] = []
        if modifiers & ShortcutChord.controlModifier != 0 { parts.append("Control") }
        if modifiers & ShortcutChord.optionModifier != 0 { parts.append("Option") }
        if modifiers & ShortcutChord.shiftModifier != 0 { parts.append("Shift") }
        if modifiers & ShortcutChord.commandModifier != 0 { parts.append("Command") }
        parts.append(keyText(keyLabel))
        return parts.joined(separator: "-")
    }

    private static func keyText(_ keyLabel: String) -> String {
        let label = keyLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? "?" : label
    }

    /// Prefer a stable name for keys that don't have a useful character.
    public static func label(forKeyCode keyCode: UInt16, characters: String) -> String {
        if let special = specialLabels[keyCode] {
            return special
        }
        if let text = SearchKeyRouting.searchableText(from: characters) {
            return text.uppercased()
        }
        return "Key \(keyCode)"
    }

    private static let specialLabels: [UInt16: String] = [
        36: "Return",
        48: "Tab",
        49: "Space",
        51: "Delete",
        53: "Esc",
        76: "Enter",
        117: "Delete",
        122: "F1",
        120: "F2",
        99: "F3",
        118: "F4",
        96: "F5",
        97: "F6",
        98: "F7",
        100: "F8",
        101: "F9",
        109: "F10",
        103: "F11",
        111: "F12",
        123: "Left",
        124: "Right",
        125: "Down",
        126: "Up"
    ]
}
