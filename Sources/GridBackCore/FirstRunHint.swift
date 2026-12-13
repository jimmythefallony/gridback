import Foundation

/// Whether to show the first-run shortcut tip.
///
/// GridBack keeps one saved file, `state.json`. There is no separate preferences
/// file. A brand-new install is a launch where that file was not already there.
/// A file written by an older version has no `firstRunHintShown` key, so an
/// update is not treated as new just because the flag is missing. This version
/// writes the flag: false on the first save, true only after the person closes the tip.
///
/// The tip is always the normal one. A shortcut that failed to register, or
/// VoiceOver using Control-Option, still gets that tip. Settings and the menu
/// already explain those cases.
public enum FirstRunHint {
    /// About a second after launch when the Launchpad question is not shown.
    public static let launchDelay: TimeInterval = 1
    /// After the Launchpad question closes. The tip is not presented inside that save.
    public static let afterImportAlert: TimeInterval = 0.3

    /// What was already on disk when this launch began.
    public enum History: Equatable, Sendable {
        /// No state file from any earlier run.
        case noSavedState
        /// A state file exists and the hint flag was never written. An older GridBack saved it.
        case previousVersion
        /// This version wrote the flag.
        case recorded(shown: Bool)
    }

    public struct Content: Equatable, Sendable {
        public var title: String
        public var message: String
        public var footnote: String
        public var changeButton: String
        public var doneButton: String
    }

    /// `savedFlag` is nil when the key is absent. That only matters when a file existed.
    public static func history(hadStateFileAtLaunch: Bool, savedFlag: Bool?) -> History {
        guard hadStateFileAtLaunch else { return .noSavedState }
        guard let savedFlag else { return .previousVersion }
        return .recorded(shown: savedFlag)
    }

    /// `force` is the debug launch argument. It shows the tip again on an existing install.
    public static func shouldPresent(history: History, force: Bool) -> Bool {
        if force { return true }
        switch history {
        case .noSavedState:
            return true
        case .previousVersion:
            return false
        case .recorded(let shown):
            return !shown
        }
    }

    /// `shortcutDisplay` is the shortcut in use now. Nothing here hard-codes one.
    public static func content(shortcutDisplay: String) -> Content {
        Content(
            title: "Open GridBack anytime",
            message: "Press \(shortcutDisplay) now to check it works. If nothing happens, choose another shortcut.",
            footnote: "Closes by itself when you press the shortcut.",
            changeButton: "Change…",
            doneButton: "Done"
        )
    }

    /// What happened while the person has not closed the tip.
    public enum Moment: Equatable, Sendable {
        /// Done, Escape, or the shortcut that closes the tip.
        case userClosed
        /// The active desktop changed. The popover window cannot move with it.
        case spaceChanged(popoverShowing: Bool, statusItemVisible: Bool)
    }

    /// What the app should do. Only `.finish` is remembered for the next launch.
    public enum Step: Equatable, Sendable {
        case ignore
        /// The icon is available and the tip is not up.
        case show
        /// Close quietly and show again under the icon. Not a dismissal.
        case reshow
        /// The icon is not on this desktop. Wait for the next change.
        case skip
        /// The person closed it. Write the flag and stop listening.
        case finish
    }

    public static func step(_ moment: Moment, userDismissed: Bool) -> Step {
        if userDismissed { return .ignore }
        switch moment {
        case .userClosed:
            return .finish
        case .spaceChanged(let popoverShowing, let statusItemVisible):
            guard statusItemVisible else { return .skip }
            return popoverShowing ? .reshow : .show
        }
    }

    /// A Space change does not count. The tip comes back on a later launch until the person closes it.
    public static func persistsShown(_ step: Step) -> Bool {
        step == .finish
    }

    /// One delay, used for a single one-shot. Not a repeating timer.
    /// After the import alert, the delay is fixed. Otherwise it finishes about a
    /// second after launch, or immediately when that second has already passed.
    public static func presentationDelay(importAlertShown: Bool, secondsSinceLaunch: TimeInterval) -> TimeInterval {
        if importAlertShown { return afterImportAlert }
        return max(0, launchDelay - secondsSinceLaunch)
    }
}

#if DEBUG
/// A debug launch can show the first-run tip again.
///
/// Release builds do not include this. The scheme row stays unticked.
public enum FirstRunHintDebug {
    /// One row in the Xcode scheme. It stays unticked until someone turns it on.
    public static let launchArgument = "-GridBackShowFirstRunHint"

    /// `-GridBackShowFirstRunHint` alone, or followed by YES.
    /// A single launch row may also be the text `-GridBackShowFirstRunHint YES`.
    /// NO, or any other value, leaves the tip on its normal once-only rule.
    public static func isEnabled(arguments: [String]) -> Bool {
        for (index, argument) in arguments.enumerated() {
            if argument == "\(launchArgument) YES" {
                return true
            }
            guard argument == launchArgument else { continue }
            let next = index + 1
            if next >= arguments.count || arguments[next].hasPrefix("-") {
                return true
            }
            return isYes(arguments[next])
        }
        return false
    }

    private static func isYes(_ value: String) -> Bool {
        switch value.lowercased() {
        case "yes", "true", "1":
            return true
        default:
            return false
        }
    }
}
#endif
