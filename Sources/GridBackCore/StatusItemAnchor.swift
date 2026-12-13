import Foundation

/// A rectangle in screen coordinates. Origin is the bottom left, y grows upward.
public struct ScreenRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public var isEmpty: Bool { width <= 0.5 || height <= 0.5 }

    public func intersects(_ other: ScreenRect) -> Bool {
        if isEmpty || other.isEmpty { return false }
        return x < other.maxX && maxX > other.x && y < other.maxY && maxY > other.y
    }
}

/// One display, in the same coordinates AppKit uses for an `NSScreen`.
public struct MenuBarDisplay: Equatable, Sendable {
    public var frame: ScreenRect
    public var visibleFrame: ScreenRect
    /// Height of the top inset that may be covered by a notch. Zero when there is none.
    public var topSafeInset: Double
    /// Menu bar area to the left of the notch. Nil when the display has no notch.
    public var auxiliaryTopLeft: ScreenRect?
    /// Menu bar area to the right of the notch. Nil when the display has no notch.
    public var auxiliaryTopRight: ScreenRect?

    public init(
        frame: ScreenRect,
        visibleFrame: ScreenRect,
        topSafeInset: Double,
        auxiliaryTopLeft: ScreenRect?,
        auxiliaryTopRight: ScreenRect?
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.topSafeInset = topSafeInset
        self.auxiliaryTopLeft = auxiliaryTopLeft
        self.auxiliaryTopRight = auxiliaryTopRight
    }
}

/// Whether the menu bar icon can anchor the first-run tip.
///
/// The caller reads `NSStatusItem.isVisible` and the button window's frame when
/// those change. Nothing here polls.
public enum StatusItemAnchor {
    /// The strip of `frame` that sits above `visibleFrame`. Empty when the menu bar is not reserving space.
    public static func menuBarBand(_ display: MenuBarDisplay) -> ScreenRect {
        let height = display.frame.maxY - display.visibleFrame.maxY
        let band = height > 0.5 ? height : 0
        return ScreenRect(
            x: display.frame.x,
            y: display.frame.maxY - band,
            width: display.frame.width,
            height: band
        )
    }

    /// The notch. When the two menu bar sides are known, this is the gap between
    /// them, so the rest of the menu bar can still anchor the tip. When only the
    /// top safe-area inset is known, that whole strip is treated as covered.
    public static func notch(_ display: MenuBarDisplay) -> ScreenRect? {
        if let left = display.auxiliaryTopLeft, let right = display.auxiliaryTopRight {
            let gap = right.x - left.maxX
            if gap > 0.5 {
                let top = max(left.maxY, right.maxY)
                let bottom = min(left.y, right.y)
                var height = top - bottom
                if display.topSafeInset > height { height = display.topSafeInset }
                if height > 0.5 {
                    return ScreenRect(x: left.maxX, y: top - height, width: gap, height: height)
                }
            }
        }
        guard display.topSafeInset > 0.5 else { return nil }
        return ScreenRect(
            x: display.frame.x,
            y: display.frame.maxY - display.topSafeInset,
            width: display.frame.width,
            height: display.topSafeInset
        )
    }

    /// True when the tip should use a small centred window instead of a popover.
    /// Hidden when the status item is not visible, the button window is missing,
    /// the window is off every screen, the window is outside the menu bar band,
    /// or the window sits in the notch.
    public static func isHidden(
        statusItemVisible: Bool,
        buttonFrame: ScreenRect?,
        displays: [MenuBarDisplay]
    ) -> Bool {
        if !statusItemVisible { return true }
        guard let buttonFrame, !buttonFrame.isEmpty else { return true }
        if !displays.contains(where: { $0.frame.intersects(buttonFrame) }) { return true }
        if !displays.contains(where: { menuBarBand($0).intersects(buttonFrame) }) { return true }
        if displays.contains(where: { notch($0)?.intersects(buttonFrame) == true }) { return true }
        return false
    }
}
