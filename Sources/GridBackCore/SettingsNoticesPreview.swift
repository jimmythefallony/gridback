#if DEBUG
import Foundation

/// A debug launch can show every optional Settings notice at once.
///
/// Release builds do not include this. The scheme row stays unticked.
/// The notices are the same sentences Settings already uses.
public enum SettingsNoticesPreview {
    /// One row in the Xcode scheme. It stays unticked until someone turns it on.
    public static let launchArgument = "-GridBackShowAllSettingsNotices"

    public struct Sample: Equatable, Sendable {
        public var hotkeyFailure: String
        public var voiceOverNote: String
        public var launchpadReason: String
        public var folderPlace: String
        public var folderStatus: String
        public var folderDetail: String
        public var folderHint: String
        public var quitNote: String
    }

    public static let sample = Sample(
        hotkeyFailure: ShortcutNotices.registrationFailure(
            shortcut: ShortcutChord.default.displayString,
            status: ShortcutNotices.alreadyRegistered
        ) ?? "",
        voiceOverNote: ShortcutNotices.voiceOverNote(
            voiceOverEnabled: true,
            usesControlAndOption: true
        ) ?? "",
        launchpadReason: LaunchpadImportBlock.noDatabase.reason,
        folderPlace: FolderAccessStatusCopy.placePhrase(.downloads, volumeKind: .none),
        folderStatus: FolderAccessStatusCopy.line(.notAllowed),
        folderDetail: FolderAccessStatusCopy.detail(.notAllowed) ?? "",
        folderHint: FolderAccessStatusCopy.hint(for: .notAllowed) ?? "",
        quitNote: "Press ⌘Q again to quit GridBack"
    )

    /// `-GridBackShowAllSettingsNotices` alone, or followed by YES.
    /// A single launch row may also be the text `-GridBackShowAllSettingsNotices YES`.
    /// NO, or any other value, leaves Settings on its normal notices.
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
