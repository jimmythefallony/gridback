import GridBackCore
import SwiftUI

/// Names UI tests use to find controls. They are not shown on screen.
enum InterfaceIdentifiers {
    static let grid = "grid"
    static let search = "search"
    static let settings = "settings"
    static let settingsScroll = SettingsFrame.scrollID
    static let settingsVersion = SettingsFrame.versionID
    static let howToUse = HowToUseGridBack.sectionID
    static let howToShortcut = HowToUseGridBack.shortcutLineID
    static let shortcut = "shortcut"
    static let hotCorner = "hotCorner"
    static let hotCornerConflict = "hotCornerConflict"
    static let trackpadPinch = "trackpadPinch"
    static let trackpadPinchNote = "trackpadPinchNote"
    static let exportLayout = "exportLayout"
    static let restoreLayout = "restoreLayout"
    static let layoutFileHeading = "layoutFileHeading"
    static let layoutFileNote = "layoutFileNote"
    static let firstRunHint = "firstRunHint"
    static let firstRunHintSecondary = "firstRunHintSecondary"
    static let firstRunHintPrimary = "firstRunHintPrimary"

    static func tile(bundleID: String) -> String {
        "tile.\(bundleID)"
    }

    static func folder(_ id: String) -> String {
        "folder.\(id)"
    }
}

extension View {
    /// Sets an identifier only when one was provided, so a tile without one stays as it was.
    @ViewBuilder
    func gridAccessibilityIdentifier(_ identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}
