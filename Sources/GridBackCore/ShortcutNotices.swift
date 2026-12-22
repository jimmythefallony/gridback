import Foundation

/// Which shortcut messages to show.
///
/// A registration warning exists only when Carbon reported an error.
/// Nothing here guesses that a shortcut is taken. The VoiceOver note is a
/// suggestion. It does not replace the shortcut.
public enum ShortcutNotices {
    /// Carbon `noErr`. Registration succeeded.
    public static let registered: Int32 = 0

    /// Carbon `eventHotKeyExistsErr`. Some other hotkey already has this combination.
    public static let alreadyRegistered: Int32 = -9878

    public static func registrationFailed(_ status: Int32) -> Bool {
        status != registered
    }

    /// Nil when `status` is success. The shortcut text is the one that failed.
    public static func registrationFailure(shortcut: String, status: Int32) -> String? {
        guard registrationFailed(status) else { return nil }
        return "Couldn't set up \(shortcut). Choose another shortcut."
    }

    /// Nil unless VoiceOver is on and the shortcut includes Control and Option.
    public static func voiceOverNote(voiceOverEnabled: Bool, usesControlAndOption: Bool) -> String? {
        guard voiceOverEnabled, usesControlAndOption else { return nil }
        return "Control-Option is used by VoiceOver. You may want to choose another shortcut."
    }

    /// Shown under the shortcut when nothing is being recorded and nothing failed.
    public static let settingsHint =
        "Default is Control-Option-G. Use F1\u{2013}F12 on its own, or combine any key with Control, Option, or Command."

    /// Settings only. Shown when the shortcut is F4 with no other keys.
    /// Nil for every other shortcut, including F4 with a modifier.
    public static func bareF4Note(for chord: ShortcutChord) -> String? {
        guard chord.isBareF4 else { return nil }
        return "If F4 opens Spotlight, press Fn + F4 or turn on standard function keys."
    }

    /// Menu copy. Nil in the same cases as `voiceOverNote`, and shorter.
    private static func menuVoiceOverNote(voiceOverEnabled: Bool, usesControlAndOption: Bool) -> String? {
        guard voiceOverNote(
            voiceOverEnabled: voiceOverEnabled,
            usesControlAndOption: usesControlAndOption
        ) != nil else {
            return nil
        }
        return "Control-Option is used by VoiceOver. Choose another shortcut."
    }

    public static func menuTitle(display: String) -> String {
        "Shortcut: \(display)"
    }

    /// The extra line under the shortcut in the menu bar menu.
    ///
    /// None when the shortcut is fine and the VoiceOver note would not show.
    /// A registration error wins, so the VoiceOver line is left out. That is the
    /// same rule as the first-run tip. A line that is present opens Settings.
    public enum MenuNotice: Equatable, Sendable {
        case none
        case voiceOver(String)
        case registrationFailure(String)

        public var title: String? {
            switch self {
            case .none:
                return nil
            case .voiceOver(let title), .registrationFailure(let title):
                return title
            }
        }

        public var opensSettings: Bool {
            title != nil
        }
    }

    /// Menu and Settings copy for one observed state.
    public struct Decision: Equatable, Sendable {
        public var menuTitle: String
        /// Shown in Settings and in the menu. Nil when registration succeeded or has not been tried.
        public var registrationFailure: String?
        /// Settings only. The menu uses `menuNotice`, which is shorter and yields to an error.
        public var voiceOverNote: String?
        /// The one extra menu line, or none.
        public var menuNotice: MenuNotice

        /// The menu item that shows `registrationFailure` opens Settings.
        public var menuFailureOpensSettings: Bool {
            registrationFailure != nil
        }
    }

    /// `registrationStatus` is nil until RegisterEventHotKey has been called.
    /// Zero is success. Any other value is an error that was actually returned.
    public static func decide(
        display: String,
        registrationStatus: Int32?,
        voiceOverEnabled: Bool,
        usesControlAndOption: Bool
    ) -> Decision {
        let failure = registrationStatus.flatMap { status in
            registrationFailure(shortcut: display, status: status)
        }
        let menuNotice: MenuNotice
        if let failure {
            menuNotice = .registrationFailure(failure)
        } else if let note = menuVoiceOverNote(
            voiceOverEnabled: voiceOverEnabled,
            usesControlAndOption: usesControlAndOption
        ) {
            menuNotice = .voiceOver(note)
        } else {
            menuNotice = .none
        }
        return Decision(
            menuTitle: menuTitle(display: display),
            registrationFailure: failure,
            voiceOverNote: voiceOverNote(
                voiceOverEnabled: voiceOverEnabled,
                usesControlAndOption: usesControlAndOption
            ),
            menuNotice: menuNotice
        )
    }
}
