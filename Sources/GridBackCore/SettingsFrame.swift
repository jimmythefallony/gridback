import Foundation

/// Size of the Settings window.
///
/// Width stays at `contentWidth`. Height follows the selected tab, and stops
/// short of the usable screen by `screenMargin` so the window stays on screen.
public enum SettingsFrame {
    public static let contentWidth: Double = 540
    /// Used only before a tab has been measured. The window then fits that tab.
    public static let preferredContentHeight: Double = 640
    /// Space kept between the window and the edges of the usable screen.
    public static let screenMargin: Double = 40
    /// Accessibility identifier for the scrolling part of Settings.
    public static let scrollID = "settingsScroll"
    /// Accessibility identifier for the version line on the Help tab.
    public static let versionID = "settingsVersion"

    /// `usableHeight` is the screen's visible height. `titleBarHeight` is the
    /// window chrome above the content, including the tab toolbar.
    public static func contentHeight(
        usableHeight: Double,
        titleBarHeight: Double,
        preferred: Double = preferredContentHeight
    ) -> Double {
        let room = usableHeight - titleBarHeight - screenMargin
        return min(preferred, max(0, room))
    }
}
