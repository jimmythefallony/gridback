import Foundation

/// What one key press means while a shortcut is being chosen.
///
/// Settings uses this. A first-run popover can use the same steps with its own
/// key surface. The caller still turns the system event into a chord.
public enum ShortcutRecording {
    public enum Step: Equatable, Sendable {
        /// Not recording, or this surface is not the one listening.
        case pass
        /// A held key repeating. Swallow it and keep recording.
        case swallow
        case cancel
        case adopt(ShortcutChord)
        case reject(ShortcutRejection)
    }

    public static func step(
        isRecording: Bool,
        surfaceIsKey: Bool,
        isRepeat: Bool,
        keyCode: UInt16,
        interpreted: Result<ShortcutChord, ShortcutRejection>
    ) -> Step {
        guard isRecording, surfaceIsKey else {
            return .pass
        }
        if isRepeat {
            return .swallow
        }
        if keyCode == SearchKeyRouting.escapeKeyCode {
            return .cancel
        }
        switch interpreted {
        case .success(let chord):
            return .adopt(chord)
        case .failure(let rejection):
            return .reject(rejection)
        }
    }
}
