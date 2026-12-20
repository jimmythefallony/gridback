import Foundation

/// Clock and one-shot dwell timer. Tests move `now` and fire the pending dwell themselves.
public protocol HotCornerTiming: AnyObject {
    var now: TimeInterval { get }
    /// Replaces any dwell that is already waiting.
    func scheduleDwell(after delay: TimeInterval, fire: @escaping () -> Void)
    func cancelDwell()
}

/// Turns pointer samples into at most one trigger per visit to a hot corner.
///
/// A visit starts a cancellable dwell. Leaving the hit zone before the dwell
/// ends drops it. After a trigger, the pointer must move `exitDistance` away
/// from that corner and `cooldown` must pass before another visit can start.
public final class HotCornerStateMachine {
    public static let dwell: TimeInterval = 0.18
    public static let cooldown: TimeInterval = 0.7

    public var corner: HotCorner
    public var displays: [ScreenRect]
    /// Fullscreen, or any other reason the corner should stay quiet.
    public var isSuppressed: () -> Bool
    public var onTrigger: () -> Void

    private let timing: HotCornerTiming
    private var phase: Phase = .idle
    private var lastPoint: ScreenPoint?

    private enum Phase: Equatable {
        case idle
        case dwelling(ScreenPoint)
        case cooling(corner: ScreenPoint, triggeredAt: TimeInterval)
    }

    public init(
        timing: HotCornerTiming,
        corner: HotCorner = .off,
        displays: [ScreenRect] = [],
        isSuppressed: @escaping () -> Bool = { false },
        onTrigger: @escaping () -> Void = {}
    ) {
        self.timing = timing
        self.corner = corner
        self.displays = displays
        self.isSuppressed = isSuppressed
        self.onTrigger = onTrigger
    }

    public func pointerMoved(to point: ScreenPoint) {
        lastPoint = point
        consider(point: point)
    }

    /// Call when the chosen corner, the display layout, or suppression may have changed
    /// without a new pointer sample.
    public func reevaluate() {
        guard let lastPoint else {
            if corner == .off || isSuppressed() {
                cancelDwellIfNeeded()
                if corner == .off { phase = .idle }
            }
            return
        }
        consider(point: lastPoint)
    }

    public func reset() {
        timing.cancelDwell()
        phase = .idle
        lastPoint = nil
    }

    private func consider(point: ScreenPoint) {
        if corner == .off {
            timing.cancelDwell()
            phase = .idle
            return
        }

        if case .cooling(let cornerPoint, let triggeredAt) = phase {
            let farEnough = point.distance(to: cornerPoint) >= HotCornerGeometry.exitDistance
            let waitedEnough = timing.now - triggeredAt >= Self.cooldown
            if farEnough && waitedEnough {
                phase = .idle
            } else {
                return
            }
        }

        if isSuppressed() {
            cancelDwellIfNeeded()
            return
        }

        if let hit = HotCornerGeometry.hitCorner(at: point, corner: corner, displays: displays) {
            if case .dwelling = phase {
                return
            }
            phase = .dwelling(hit)
            timing.scheduleDwell(after: Self.dwell) { [weak self] in
                self?.dwellElapsed()
            }
            return
        }

        cancelDwellIfNeeded()
    }

    private func dwellElapsed() {
        guard case .dwelling(let cornerPoint) = phase else { return }
        guard corner != .off, !isSuppressed() else {
            phase = .idle
            return
        }
        guard let lastPoint,
              HotCornerGeometry.hitCorner(at: lastPoint, corner: corner, displays: displays) == cornerPoint
                || lastPoint.distance(to: cornerPoint) <= HotCornerGeometry.hitRadius else {
            phase = .idle
            return
        }
        phase = .cooling(corner: cornerPoint, triggeredAt: timing.now)
        onTrigger()
    }

    private func cancelDwellIfNeeded() {
        if case .dwelling = phase {
            timing.cancelDwell()
            phase = .idle
        }
    }
}
