import AppKit
import GridBackCore

/// Shared shortcut recorder.
///
/// Settings calls this while its window is key. A first-run popover can use
/// the same type and pass its own key surface.
struct ShortcutRecorder {
    var isRecording: () -> Bool
    var surfaceIsKey: () -> Bool
    var onCancel: () -> Void
    var onAdopt: (ShortcutChord) -> Void
    var onReject: (ShortcutRejection) -> Void

    func consume(_ event: NSEvent) -> Bool {
        let step = ShortcutRecording.step(
            isRecording: isRecording(),
            surfaceIsKey: surfaceIsKey(),
            isRepeat: event.isARepeat,
            keyCode: event.keyCode,
            interpreted: ShortcutCapture.interpret(event)
        )
        switch step {
        case .pass:
            return false
        case .swallow:
            return true
        case .cancel:
            onCancel()
            return true
        case .adopt(let chord):
            onAdopt(chord)
            return true
        case .reject(let rejection):
            onReject(rejection)
            return true
        }
    }
}
