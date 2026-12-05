import Foundation

/// What to do with the Carbon shortcut after an `NSAlert` modal run loop.
///
/// `RegisterEventHotKey` goes silent when that run loop ends. The saved shortcut
/// is unchanged. A launch that never shows an alert keeps the registration from startup.
public enum ModalAlertHotkey {
    public enum Registration: Equatable, Sendable {
        /// The shortcut registered at launch is still live.
        case keep
        /// The same shortcut has to be registered again.
        case reregister
    }

    public static func registration(afterModalAlert: Bool) -> Registration {
        afterModalAlert ? .reregister : .keep
    }
}
