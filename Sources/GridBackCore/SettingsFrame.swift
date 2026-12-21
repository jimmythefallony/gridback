import Foundation

/// Size of the Settings window.
///
/// The content stays at the preferred size when the screen has room.
/// On a shorter screen the window, including its title bar, stops short of
/// the usable height by `screenMargin`.
public enum SettingsFrame {
    public static let contentWidth: Double = 460
    /// Tall enough for the Opening tab while its overlap notes are showing.
    /// A shorter screen uses `contentHeight`, and that tab scrolls.
    public static let preferredContentHeight: Double = 760
    /// Space kept between the window and the edges of the usable screen.
    public static let screenMargin: Double = 40
    /// Accessibility identifier for the scrolling part of Settings.
    public static let scrollID = "settingsScroll"
    /// Accessibility identifier for the version line pinned under the scroll view.
    public static let versionID = "settingsVersion"

    /// `usableHeight` is the screen's visible height. `titleBarHeight` is the
    /// window chrome above the content, so the whole window stays on screen.
    public static func contentHeight(usableHeight: Double, titleBarHeight: Double) -> Double {
        let room = usableHeight - titleBarHeight - screenMargin
        return min(preferredContentHeight, max(0, room))
    }
}
