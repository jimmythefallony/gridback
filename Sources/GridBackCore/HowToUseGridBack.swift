import Foundation

/// The short How to use GridBack lines on the Help tab of Settings.
///
/// The first line follows the shortcut in use. VoiceOver reads that shortcut
/// as words, in the same order the symbols are shown.
public enum HowToUseGridBack {
    public static let heading = "How to use GridBack"
    /// Accessibility identifier for the heading. A later caller can scroll to this id.
    public static let sectionID = "howToUse"
    /// Accessibility identifier for the line that names the current shortcut.
    public static let shortcutLineID = "howToShortcut"

    public struct Line: Equatable, Sendable {
        public var text: String
        public var accessibilityLabel: String

        public init(text: String, accessibilityLabel: String) {
            self.text = text
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public static func lines(shortcut: ShortcutChord) -> [Line] {
        let quitDisplay = ShortcutFormatting.display(
            modifiers: ShortcutChord.commandModifier,
            keyLabel: "Q"
        )
        let quitSpoken = ShortcutFormatting.spoken(
            modifiers: ShortcutChord.commandModifier,
            keyLabel: "Q"
        )
        return [
            Line(
                text: "Press \(shortcut.displayString) to open or close the grid.",
                accessibilityLabel: "Press \(shortcut.spokenString) to open or close the grid."
            ),
            line("Type to search for an app. Press Return to open the one that's selected."),
            line("Press Escape, or click an empty part of the grid, to close it."),
            line("To make a folder, drag an app onto another and rest until the folder shape turns bold."),
            line("Swipe left or right with two fingers, or press the arrow keys, to change pages."),
            Line(
                text: "To quit GridBack, press \(quitDisplay) twice.",
                accessibilityLabel: "To quit GridBack, press \(quitSpoken) twice."
            )
        ]
    }

    private static func line(_ text: String) -> Line {
        Line(text: text, accessibilityLabel: text)
    }
}
