import Foundation

/// Opt-in four- or five-finger trackpad pinch. Off until Settings turns it on.
public enum TrackpadPinchSetting {
    /// Saved in `UserDefaults`. Missing or unknown values stay off.
    public static let defaultsKey = "trackpadPinchEnabled"

    public static let title = "Trackpad pinch"
    public static let detail = "Pinch in with 4 or 5 fingers to open, pinch out to close"
    /// Shown in Settings only while the pinch is on.
    /// macOS 26 renamed this Trackpad gesture from Launchpad to Apps.
    public static let systemGestureNote =
        "If macOS opens Apps at the same time, turn off Apps in System Settings → Trackpad → More Gestures."

    public static func load(from defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? false
    }

    public static func save(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: defaultsKey)
    }
}

/// One finger on the trackpad, in the 0...1 coordinates MultitouchSupport reports.
public struct TrackpadTouchPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// What a finished pinch should do. Nil from the state machine means no change.
public enum TrackpadPinchTrigger: Equatable, Sendable {
    case open
    case close
}

/// Finger-spread helpers. Tests feed synthetic points; the monitor feeds live ones.
public enum TrackpadPinchGeometry {
    /// Mean distance of `touches` from their centroid. Zero when there are no touches.
    public static func spread(of touches: [TrackpadTouchPoint]) -> Double {
        guard !touches.isEmpty else { return 0 }
        let count = Double(touches.count)
        let centroidX = touches.reduce(0) { $0 + $1.x } / count
        let centroidY = touches.reduce(0) { $0 + $1.y } / count
        let total = touches.reduce(0.0) { partial, touch in
            let dx = touch.x - centroidX
            let dy = touch.y - centroidY
            return partial + (dx * dx + dy * dy).squareRoot()
        }
        return total / count
    }
}

/// Documented MultitouchSupport touch-record layout.
///
/// The private `MTTouch` record is 96 bytes on both arm64 and x86_64. `timestamp`
/// is a `Double`, so four padding bytes follow `frame`. The monitor reads `state`
/// and the normalized position by these offsets rather than by linking the framework.
public enum MultitouchTouchLayout {
    public static let stride = 96
    public static let frameOffset = 0
    public static let timestampOffset = 8
    public static let identifierOffset = 16
    public static let stateOffset = 20
    public static let normalizedXOffset = 32
    public static let normalizedYOffset = 36
    /// More than this in one frame is treated as a bad read, not a gesture.
    public static let maximumTouchesPerFrame = 16

    public static let stateMakeTouch: Int32 = 3
    public static let stateTouching: Int32 = 4

    /// True when the finger is on the glass. Hover, lift, and linger do not count.
    public static func isTouching(state: Int32) -> Bool {
        state == stateMakeTouch || state == stateTouching
    }
}
