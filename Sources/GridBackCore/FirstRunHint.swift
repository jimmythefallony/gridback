import Foundation

/// The first-run shortcut tip: whether to show it, which version, and when it counts as closed.
///
/// GridBack keeps one saved file, `state.json`. There is no separate preferences
/// file. A brand-new install is a launch where that file was not already there.
/// A file written by an older version has no `firstRunHintShown` key, so an
/// update is not treated as new just because the flag is missing. This version
/// writes the flag: false on the first save, true only after the person closes the tip.
///
/// A failed shortcut and VoiceOver each get their own wording. When the menu bar
/// icon is hidden, the same note is a small window in the centre of the screen.
/// Showing the tip, or a desktop change, does not write the flag.
public enum FirstRunHint {
    /// About a second after launch when the Launchpad question is not shown.
    public static let launchDelay: TimeInterval = 1
    /// After the Launchpad question closes. The tip is not presented inside that save.
    public static let afterImportAlert: TimeInterval = 0.3

    public enum Variant: Equatable, Sendable {
        /// The shortcut is registered. The person can press it to open the grid.
        case welcome
        /// RegisterEventHotKey returned an error, including the debug simulation.
        case registrationFailed
        /// VoiceOver is on and the shortcut uses Control-Option.
        case voiceOver
    }

    public enum Recorder: Equatable, Sendable {
        /// Hidden until Change… or Choose Shortcut…. A typed shortcut is saved immediately.
        case onRequest
        /// Shown straight away. Save stays disabled until a shortcut is typed.
        case untilSaved
    }

    public enum ButtonAction: Equatable, Sendable {
        case dismiss
        case revealRecorder
        case saveShortcut
    }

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
        public var footnote: String?
        /// The left button.
        public var secondaryButton: String
        public var secondaryAction: ButtonAction
        /// The right button. It is the default.
        public var primaryButton: String
        public var primaryAction: ButtonAction
        public var primaryIsDefault: Bool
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

    /// A real registration error wins. The shortcut does not work, so the tip
    /// offers to replace it. Nil means registration has not been tried, which is
    /// not an error, so the VoiceOver note can still apply.
    public static func variant(
        registrationStatus: Int32?,
        voiceOverEnabled: Bool,
        usesControlAndOption: Bool
    ) -> Variant {
        if let registrationStatus, ShortcutNotices.registrationFailed(registrationStatus) {
            return .registrationFailed
        }
        if ShortcutNotices.voiceOverNote(
            voiceOverEnabled: voiceOverEnabled,
            usesControlAndOption: usesControlAndOption
        ) != nil {
            return .voiceOver
        }
        return .welcome
    }

    public static func recorder(for variant: Variant) -> Recorder {
        switch variant {
        case .welcome, .registrationFailed:
            return .onRequest
        case .voiceOver:
            return .untilSaved
        }
    }

    /// `shortcutDisplay` is the shortcut in use now. Nothing here hard-codes one.
    public static func content(variant: Variant, shortcutDisplay: String) -> Content {
        switch variant {
        case .welcome:
            return Content(
                title: "Open GridBack anytime",
                message: "Press \(shortcutDisplay) now to check it works. If nothing happens, choose another shortcut.",
                footnote: "Closes by itself when you press the shortcut.",
                secondaryButton: "Change…",
                secondaryAction: .revealRecorder,
                primaryButton: "Done",
                primaryAction: .dismiss,
                primaryIsDefault: true
            )
        case .registrationFailed:
            return Content(
                title: "Couldn't set up \(shortcutDisplay)",
                message: "Choose another shortcut.",
                footnote: nil,
                secondaryButton: "Later",
                secondaryAction: .dismiss,
                primaryButton: "Choose Shortcut…",
                primaryAction: .revealRecorder,
                primaryIsDefault: true
            )
        case .voiceOver:
            return Content(
                title: "Choose a shortcut for GridBack",
                message: "Control-Option is used by VoiceOver.",
                footnote: nil,
                secondaryButton: "Later",
                secondaryAction: .dismiss,
                primaryButton: "Save",
                primaryAction: .saveShortcut,
                primaryIsDefault: true
            )
        }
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
        /// The icon cannot anchor a popover. The centred window is used instead. Not a dismissal.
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

    /// Where the tip sits after `step`. Nil means do not move it: there is nothing
    /// to do, or the person has closed it. `.window` and `.keepWindow` are the
    /// centred fallback. Neither they nor `.popover` write the flag.
    public enum Placement: Equatable, Sendable {
        case popover
        /// Show the centred window. The icon cannot anchor a popover.
        case window
        /// The centred window is already up. It can sit on every desktop, so leave it.
        case keepWindow
    }

    public static func placement(_ step: Step, windowShowing: Bool) -> Placement? {
        switch step {
        case .show, .reshow:
            return .popover
        case .skip:
            return windowShowing ? .keepWindow : .window
        case .ignore, .finish:
            return nil
        }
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
