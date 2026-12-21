import Foundation

/// A System Settings pane GridBack can open. GridBack never changes the preference itself.
public enum SystemSettingsPane: String, CaseIterable, Equatable, Hashable, Sendable {
    case keyboard
    case desktopAndDock
    case trackpad

    /// Tried first. The extension id is the pane macOS 26 uses for that settings area.
    public var urlString: String {
        switch self {
        case .keyboard:
            return "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        case .desktopAndDock:
            return "x-apple.systempreferences:com.apple.Desktop-Settings.extension"
        case .trackpad:
            return "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"
        }
    }

    /// Spoken instead of the shared button title, so VoiceOver names the pane.
    public var accessibilityLabel: String {
        switch self {
        case .keyboard:
            return "Open Keyboard in System Settings"
        case .desktopAndDock:
            return "Open Desktop and Dock in System Settings"
        case .trackpad:
            return "Open Trackpad in System Settings"
        }
    }
}

/// URL order for one System Settings link.
///
/// The pane URL comes first. If that pane cannot be opened, the general
/// System Settings URL is the fallback. Both are `x-apple.systempreferences:`
/// links. Nothing here contacts the network.
public enum SystemSettingsLink {
    public static let fallbackURLString = "x-apple.systempreferences:"
    public static let openButtonTitle = "Open System Settings…"

    /// Primary, then fallback. A primary that is already the fallback is not repeated.
    public static func candidateURLStrings(for pane: SystemSettingsPane) -> [String] {
        let primary = pane.urlString
        guard primary != fallbackURLString else { return [fallbackURLString] }
        return [primary, fallbackURLString]
    }

    /// Drops a string that is not a URL. The fallback remains when the primary is not.
    public static func candidateURLs(for pane: SystemSettingsPane) -> [URL] {
        candidateURLStrings(for: pane).compactMap(URL.init(string:))
    }

    /// The first candidate `canOpen` accepts. Nil when none of them can.
    public static func urlToOpen(for pane: SystemSettingsPane, canOpen: (URL) -> Bool) -> URL? {
        candidateURLs(for: pane).first(where: canOpen)
    }
}
