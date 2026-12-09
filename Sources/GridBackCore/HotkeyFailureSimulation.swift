#if DEBUG
import Foundation

/// A debug launch can pretend shortcut registration failed.
///
/// Release builds do not include this. The status is the same Carbon error
/// the normal notice path already understands.
public enum HotkeyFailureSimulation {
    /// One row in the Xcode scheme. It stays unticked until someone turns it on.
    public static let launchArgument = "-GridBackSimulateHotkeyFailure"

    /// Carbon `eventHotKeyExistsErr`.
    public static let status: Int32 = ShortcutNotices.alreadyRegistered

    /// `-GridBackSimulateHotkeyFailure` alone, or followed by YES.
    /// A single launch row may also be the text `-GridBackSimulateHotkeyFailure YES`.
    /// NO, or any other value, leaves registration alone.
    public static func isEnabled(arguments: [String]) -> Bool {
        for (index, argument) in arguments.enumerated() {
            if argument == "\(launchArgument) YES" {
                return true
            }
            guard argument == launchArgument else { continue }
            let next = index + 1
            if next >= arguments.count || arguments[next].hasPrefix("-") {
                return true
            }
            return isYes(arguments[next])
        }
        return false
    }

    private static func isYes(_ value: String) -> Bool {
        switch value.lowercased() {
        case "yes", "true", "1":
            return true
        default:
            return false
        }
    }
}
#endif
