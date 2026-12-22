import Foundation

/// How a floating GridBack surface is drawn.
///
/// Liquid Glass is the normal look. Reduce Transparency replaces it with an
/// opaque fill and a one-point border. Increase Contrast thickens that border
/// to two points and turns on a focus ring. The fill follows the ink, which
/// is also what sets the window appearance: a dark fill under light ink, and
/// a white fill under dark ink. Labels then stay readable on a photo and on
/// a bright wallpaper.
public enum GridBackGlass {
    public enum Mode: Equatable, Sendable {
        case liquidGlass
        case solid
    }

    public struct Style: Equatable, Sendable {
        public var mode: Mode
        /// Zero when the glass rim is enough on its own.
        public var borderWidth: Double
        public var fill: InkColor
        public var border: InkColor
        /// Zero unless Increase Contrast is on. The view draws it only while focused.
        public var focusRingWidth: Double
        public var focusRing: InkColor
        /// Magnifying glass and search placeholder.
        public var quiet: InkColor
    }

    public static let standardBorderWidth: Double = 1
    public static let strongBorderWidth: Double = 2
    public static let strongFocusRingWidth: Double = 2

    /// `liquidGlassAvailable` is the caller's `#available(macOS 26.0, *)` result.
    /// This function does not look at the operating system itself.
    public static func style(
        ink: Ink,
        reduceTransparency: Bool,
        increaseContrast: Bool,
        liquidGlassAvailable: Bool
    ) -> Style {
        let useGlass = liquidGlassAvailable && !reduceTransparency
        let borderWidth: Double
        if increaseContrast {
            borderWidth = strongBorderWidth
        } else if useGlass {
            borderWidth = 0
        } else {
            borderWidth = standardBorderWidth
        }
        let rim = border(for: ink)
        return Style(
            mode: useGlass ? .liquidGlass : .solid,
            borderWidth: borderWidth,
            fill: fill(for: ink),
            border: rim,
            focusRingWidth: increaseContrast ? strongFocusRingWidth : 0,
            focusRing: rim,
            quiet: increaseContrast ? ink.label : ink.muted
        )
    }

    /// Opaque control fill. Light ink (white letters, dark window) gets the
    /// dark surface. Dark ink gets white.
    private static func fill(for ink: Ink) -> InkColor {
        switch ink {
        case .light:
            return .srgb(
                red: Double(0x1C) / 255,
                green: Double(0x1C) / 255,
                blue: Double(0x1E) / 255,
                opacity: 1
            )
        case .dark:
            return .white(opacity: 1)
        }
    }

    /// The rim is the same colour as the label, so it stays crisp on the fill.
    private static func border(for ink: Ink) -> InkColor {
        ink.label
    }
}
