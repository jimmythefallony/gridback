import Foundation

/// A press on an icon, separate from where the drag is later saved.
/// Movement past `threshold` starts a drag. Escape cancels it, and the pointer
/// cannot resume that drag. A later mouse-up does not launch or commit.
public struct IconPress: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case pressed(id: String, originX: Double, originY: Double)
        case dragging(id: String)
        case cancelled
    }

    public enum Output: Equatable, Sendable {
        case none
        case launch(id: String)
        case beginDrag(id: String)
        case move
        case commit
        case cancel
    }

    public static let threshold: Double = 12

    public private(set) var phase: Phase = .idle

    public init() {}

    public mutating func down(id: String?, x: Double, y: Double) -> Output {
        guard let id else { return .none }
        phase = .pressed(id: id, originX: x, originY: y)
        return .none
    }

    public mutating func move(x: Double, y: Double) -> Output {
        switch phase {
        case .pressed(let id, let originX, let originY):
            let dx = x - originX
            let dy = y - originY
            if dx * dx + dy * dy >= Self.threshold * Self.threshold {
                phase = .dragging(id: id)
                return .beginDrag(id: id)
            }
            return .none
        case .dragging:
            return .move
        case .idle, .cancelled:
            return .none
        }
    }

    public mutating func up() -> Output {
        switch phase {
        case .pressed(let id, _, _):
            phase = .idle
            return .launch(id: id)
        case .dragging:
            phase = .idle
            return .commit
        case .idle, .cancelled:
            return .none
        }
    }

    /// Ends a press or a drag. Later moves and the mouse-up do nothing until a new down.
    public mutating func escape() -> Output {
        switch phase {
        case .pressed, .dragging:
            phase = .cancelled
            return .cancel
        case .idle, .cancelled:
            return .none
        }
    }
}
