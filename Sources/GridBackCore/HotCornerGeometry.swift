import Foundation

/// A point in the same Cocoa screen coordinates as `ScreenRect`.
public struct ScreenPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: ScreenPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// Outer corners of each display, and the small hit zone around the chosen corner.
///
/// Frames use Cocoa global screen coordinates: origin at the bottom left, y growing up.
/// A corner is outer when no other display touches that point, so a shared seam
/// between two monitors is not a hot corner.
public enum HotCornerGeometry {
    /// Pointer must be this close to the corner to start a dwell.
    public static let hitRadius: Double = 6
    /// After a trigger, the pointer must move at least this far from that corner.
    public static let exitDistance: Double = 44
    /// Shared edges can land a fraction of a point apart.
    public static let touchEpsilon: Double = 0.5

    public static func cornerPoint(_ corner: HotCorner, in frame: ScreenRect) -> ScreenPoint? {
        switch corner {
        case .off:
            return nil
        case .topLeft:
            return ScreenPoint(x: frame.x, y: frame.maxY)
        case .topRight:
            return ScreenPoint(x: frame.maxX, y: frame.maxY)
        case .bottomLeft:
            return ScreenPoint(x: frame.x, y: frame.y)
        case .bottomRight:
            return ScreenPoint(x: frame.maxX, y: frame.y)
        }
    }

    /// True outer corners of `corner` across `displays`. Shared seams are left out.
    public static func outerCorners(corner: HotCorner, displays: [ScreenRect]) -> [ScreenPoint] {
        guard corner != .off else { return [] }
        var points: [ScreenPoint] = []
        for (index, display) in displays.enumerated() {
            guard !display.isEmpty, let point = cornerPoint(corner, in: display) else { continue }
            if isOuter(point, ownerIndex: index, displays: displays) {
                points.append(point)
            }
        }
        return points
    }

    /// The outer corner whose hit zone contains `point`. Nil when the pointer is elsewhere.
    public static func hitCorner(
        at point: ScreenPoint,
        corner: HotCorner,
        displays: [ScreenRect],
        radius: Double = hitRadius
    ) -> ScreenPoint? {
        outerCorners(corner: corner, displays: displays).first {
            point.distance(to: $0) <= radius
        }
    }

    public static func isOuter(
        _ point: ScreenPoint,
        ownerIndex: Int,
        displays: [ScreenRect]
    ) -> Bool {
        for (index, display) in displays.enumerated() where index != ownerIndex {
            if contains(display, point, epsilon: touchEpsilon) {
                return false
            }
        }
        return true
    }

    private static func contains(_ frame: ScreenRect, _ point: ScreenPoint, epsilon: Double) -> Bool {
        point.x >= frame.x - epsilon
            && point.x <= frame.maxX + epsilon
            && point.y >= frame.y - epsilon
            && point.y <= frame.maxY + epsilon
    }
}
