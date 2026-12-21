import Foundation

/// Which screen corner opens and closes the grid. Off until the person picks one.
public enum HotCorner: String, CaseIterable, Equatable, Hashable, Sendable {
    case off
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    /// Saved in `UserDefaults`. Missing or unknown values stay off.
    public static let defaultsKey = "hotCorner"

    /// Settings label. Off is first so the picker matches the default.
    public var displayLabel: String {
        switch self {
        case .off: return "Off"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }

    /// Dock preference key for this corner. Nil when GridBack is not using a corner.
    public var dockCornerKey: String? {
        switch self {
        case .off: return nil
        case .topLeft: return "wvous-tl-corner"
        case .topRight: return "wvous-tr-corner"
        case .bottomLeft: return "wvous-bl-corner"
        case .bottomRight: return "wvous-br-corner"
        }
    }

    public var dockModifierKey: String? {
        dockCornerKey.map { "\($0)-modifier" }
    }

    public static func load(from defaults: UserDefaults = .standard) -> HotCorner {
        guard let raw = defaults.string(forKey: defaultsKey),
              let corner = HotCorner(rawValue: raw) else {
            return .off
        }
        return corner
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// Read-only look at the macOS Dock hot corner for the same screen corner.
///
/// Action `0` and `1` are unused or disabled. A modifier other than `0` means
/// the Dock corner only runs while that key is held, so a plain pointer move
/// does not collide.
public enum DockHotCornerConflict {
    public static func isActive(action: Int?, modifier: Int?) -> Bool {
        let action = action ?? 0
        let modifier = modifier ?? 0
        return action != 0 && action != 1 && modifier == 0
    }

    /// Calm Settings note. Nil when GridBack is off or the Dock is not using that corner.
    public static func note(chosen: HotCorner, action: Int?, modifier: Int?) -> String? {
        guard chosen != .off, isActive(action: action, modifier: modifier) else {
            return nil
        }
        return "macOS already uses the \(chosen.displayLabel.lowercased()) corner. You can keep this choice, or pick a different corner."
    }
}
