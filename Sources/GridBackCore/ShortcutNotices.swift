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

    public static func menuTitle(display: String) -> String {
        "Shortcut: \(display)"
    }

    /// Menu and Settings copy for one observed state.
    public struct Decision: Equatable, Sendable {
        public var menuTitle: String
        /// Shown in Settings and in the menu. Nil when registration succeeded or has not been tried.
        public var registrationFailure: String?
        /// Settings only.
        public var voiceOverNote: String?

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
        return Decision(
            menuTitle: menuTitle(display: display),
            registrationFailure: failure,
            voiceOverNote: voiceOverNote(
                voiceOverEnabled: voiceOverEnabled,
                usesControlAndOption: usesControlAndOption
            )
        )
    }
}
