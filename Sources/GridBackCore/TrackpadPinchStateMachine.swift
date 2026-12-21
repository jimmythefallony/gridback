import Foundation

/// Turns trackpad touch frames into at most one open or close per gesture.
///
/// Only four or five fingers can arm a gesture. One- to three-finger frames are
/// ignored so scrolling, two-finger zoom, and three-finger Mission Control never
/// fire. A pinch-in opens when the grid is closed. A pinch-out closes when the
/// grid is open. After a trigger, the fingers must lift and `cooldown` must pass
/// before another gesture can start.
public final class TrackpadPinchStateMachine {
    public static let cooldown: TimeInterval = 0.7
    /// Resting fingers sit closer than this. A real pinch starts more spread out.
    public static let minimumBaselineSpread: Double = 0.08
    public static let pinchInRatio: Double = 0.72
    public static let pinchOutRatio: Double = 1.28
    public static let minimumSpreadDelta: Double = 0.035
    /// A single frame with the wrong finger count does not cancel or re-arm.
    public static let flickerToleranceFrames = 1
    /// Frames of four or five fingers before the baseline spread is recorded.
    public static let settleFrames = 2

    /// True while GridBack's grid is on screen. Pinch-in opens only when this is false.
    public var gridIsOpen: Bool
    /// Fullscreen, or any other reason an open should stay quiet. Close is unaffected.
    public var isOpenSuppressed: () -> Bool

    private var phase: Phase = .idle
    private var missFrames = 0

    private enum Phase: Equatable {
        case idle
        case settling(seen: Int, fingerCount: Int)
        case tracking(baseline: Double, fingerCount: Int)
        case spent(triggeredAt: TimeInterval, lifted: Bool)
    }

    public init(
        gridIsOpen: Bool = false,
        isOpenSuppressed: @escaping () -> Bool = { false }
    ) {
        self.gridIsOpen = gridIsOpen
        self.isOpenSuppressed = isOpenSuppressed
    }

    /// Feeds one frame. `touches` are the fingers currently on the glass.
    @discardableResult
    public func process(touches: [TrackpadTouchPoint], at timestamp: TimeInterval) -> TrackpadPinchTrigger? {
        let count = touches.count
        if count == 4 || count == 5 {
            missFrames = 0
            return handleActive(touches: touches, fingerCount: count, timestamp: timestamp)
        }

        missFrames += 1
        if missFrames <= Self.flickerToleranceFrames, isHoldingGesture {
            return nil
        }
        handleLift(timestamp: timestamp)
        return nil
    }

    public func reset() {
        phase = .idle
        missFrames = 0
    }

    private var isHoldingGesture: Bool {
        switch phase {
        case .idle:
            return false
        case .settling, .tracking, .spent:
            return true
        }
    }

    private func handleActive(
        touches: [TrackpadTouchPoint],
        fingerCount: Int,
        timestamp: TimeInterval
    ) -> TrackpadPinchTrigger? {
        switch phase {
        case .spent(let triggeredAt, let lifted):
            if lifted, timestamp - triggeredAt >= Self.cooldown {
                phase = .idle
                return handleActive(touches: touches, fingerCount: fingerCount, timestamp: timestamp)
            }
            return nil

        case .idle:
            phase = .settling(seen: 1, fingerCount: fingerCount)
            return nil

        case .settling(let seen, let previousCount):
            if previousCount != fingerCount {
                phase = .settling(seen: 1, fingerCount: fingerCount)
                return nil
            }
            let next = seen + 1
            if next < Self.settleFrames {
                phase = .settling(seen: next, fingerCount: fingerCount)
                return nil
            }
            let baseline = TrackpadPinchGeometry.spread(of: touches)
            phase = .tracking(baseline: baseline, fingerCount: fingerCount)
            return nil

        case .tracking(let baseline, let previousCount):
            if previousCount != fingerCount {
                // Four became five, or the reverse. Take a new baseline and wait.
                let nextBaseline = TrackpadPinchGeometry.spread(of: touches)
                phase = .tracking(baseline: nextBaseline, fingerCount: fingerCount)
                return nil
            }
            return consider(touches: touches, baseline: baseline, timestamp: timestamp)
        }
    }

    private func consider(
        touches: [TrackpadTouchPoint],
        baseline: Double,
        timestamp: TimeInterval
    ) -> TrackpadPinchTrigger? {
        guard baseline >= Self.minimumBaselineSpread else { return nil }
        let spread = TrackpadPinchGeometry.spread(of: touches)
        guard spread.isFinite else { return nil }

        if !gridIsOpen {
            let contracted = spread <= baseline * Self.pinchInRatio
                && baseline - spread >= Self.minimumSpreadDelta
            guard contracted, !isOpenSuppressed() else { return nil }
            phase = .spent(triggeredAt: timestamp, lifted: false)
            return .open
        }

        let expanded = spread >= baseline * Self.pinchOutRatio
            && spread - baseline >= Self.minimumSpreadDelta
        guard expanded else { return nil }
        phase = .spent(triggeredAt: timestamp, lifted: false)
        return .close
    }

    private func handleLift(timestamp: TimeInterval) {
        missFrames = 0
        switch phase {
        case .spent(let triggeredAt, _):
            if timestamp - triggeredAt >= Self.cooldown {
                phase = .idle
            } else {
                phase = .spent(triggeredAt: triggeredAt, lifted: true)
            }
        case .idle, .settling, .tracking:
            phase = .idle
        }
    }
}
