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
    static let shortcut = SettingsSectionID.shortcut
    static let hotCorner = SettingsSectionID.hotCorner
    static let hotCornerConflict = SettingsSectionID.hotCornerConflict
    static let trackpadPinch = SettingsSectionID.trackpadPinch
    static let trackpadPinchNote = SettingsSectionID.trackpadPinchNote
    static let exportLayout = SettingsSectionID.exportLayout
    static let restoreLayout = SettingsSectionID.restoreLayout
    static let layoutFileHeading = SettingsSectionID.layoutFileHeading
    static let layoutFileNote = SettingsSectionID.layoutFileNote
    static let launchpadImport = SettingsSectionID.launchpadImport
    static let wallpaperFolder = SettingsSectionID.wallpaperFolder
    static let loginItem = SettingsSectionID.loginItem
    static let folderHaptic = SettingsSectionID.folderHaptic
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
