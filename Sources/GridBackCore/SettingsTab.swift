import Foundation

/// The four Settings tabs, in toolbar order.
///
/// A menu item or an error notice passes a section id. `SettingsReveal` turns
/// that id into the tab that holds it. An unknown id leaves the current tab
/// alone, so a plain Settings open does not jump.
public enum SettingsTab: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case general
    case opening
    case layout
    case help

    public var id: String { rawValue }

    /// One word, shown under the symbol.
    public var title: String {
        switch self {
        case .general: return "General"
        case .opening: return "Opening"
        case .layout: return "Layout"
        case .help: return "Help"
        }
    }

    /// SF Symbol drawn with the label. These are the Settings tab icons.
    public var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .opening: return "arrow.up.forward.app"
        case .layout: return "square.grid.2x2"
        case .help: return "questionmark.circle"
        }
    }

    /// Accessibility identifier for the toolbar tab. Not shown on screen.
    public var accessibilityIdentifier: String {
        "settingsTab.\(rawValue)"
    }

    /// The tab that contains `sectionID`. Nil when this id is not a Settings section.
    public static func tab(forSectionID sectionID: String) -> SettingsTab? {
        if sectionID.hasPrefix("howTo") {
            return .help
        }
        switch sectionID {
        case SettingsSectionID.version:
            return .help
        case SettingsSectionID.shortcut,
             SettingsSectionID.hotCorner,
             SettingsSectionID.hotCornerConflict,
             SettingsSectionID.trackpadPinch,
             SettingsSectionID.trackpadPinchNote:
            return .opening
        case SettingsSectionID.layoutFileHeading,
             SettingsSectionID.layoutFileNote,
             SettingsSectionID.exportLayout,
             SettingsSectionID.restoreLayout,
             SettingsSectionID.launchpadImport,
             SettingsSectionID.wallpaperFolder:
            return .layout
        case SettingsSectionID.loginItem,
             SettingsSectionID.folderHaptic,
             "general":
            return .general
        default:
            return nil
        }
    }
}

/// Identifiers a deep link can name. The view uses the same strings.
public enum SettingsSectionID {
    public static let shortcut = "shortcut"
    public static let hotCorner = "hotCorner"
    public static let hotCornerConflict = "hotCornerConflict"
    public static let trackpadPinch = "trackpadPinch"
    public static let trackpadPinchNote = "trackpadPinchNote"
    public static let layoutFileHeading = "layoutFileHeading"
    public static let layoutFileNote = "layoutFileNote"
    public static let exportLayout = "exportLayout"
    public static let restoreLayout = "restoreLayout"
    public static let launchpadImport = "launchpadImport"
    public static let wallpaperFolder = "wallpaperFolder"
    public static let loginItem = "loginItem"
    public static let folderHaptic = "folderHaptic"
    public static let howTo = HowToUseGridBack.sectionID
    public static let howToShortcut = HowToUseGridBack.shortcutLineID
    public static let version = SettingsFrame.versionID
}

/// Where `reveal(sectionID:)` should land.
public struct SettingsDestination: Equatable, Sendable {
    public var tab: SettingsTab
    /// Nil when the tab should not scroll. The section is already the top of a short tab,
    /// or the request did not name a section.
    public var sectionID: String?

    public init(tab: SettingsTab, sectionID: String?) {
        self.tab = tab
        self.sectionID = sectionID
    }
}

public enum SettingsReveal {
    /// Nil, blank, and unknown ids keep `current` and do not scroll.
    /// A known id switches to that section's tab and asks the tab to show it.
    public static func destination(sectionID: String?, current: SettingsTab) -> SettingsDestination {
        let trimmed = sectionID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, let tab = SettingsTab.tab(forSectionID: trimmed) else {
            return SettingsDestination(tab: current, sectionID: nil)
        }
        return SettingsDestination(tab: tab, sectionID: trimmed)
    }
}
