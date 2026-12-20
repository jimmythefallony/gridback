import Carbon
import Foundation
import GridBackCore
import os

/// Registers one system-wide shortcut with Carbon `RegisterEventHotKey`.
///
/// That API consumes the keystroke, so the front app does not also see it, and
/// it does not ask for Accessibility access. The call is old, but it is still
/// the mechanism menu-bar apps use for a configurable shortcut. If registration
/// fails, the status code is returned. The menu then says the shortcut could
/// not be set up, and that item opens Settings. Open and Quit keep working.
final class GlobalHotkeyCenter {
    private let signature: FourCharCode = 0x4744424B // GDBK
    private let hotKeyID = UInt32(1)
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let target = HotKeyTarget()
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "hotkey")

    func register(_ chord: ShortcutChord, onPress: @escaping () -> Void) -> OSStatus {
        target.onPress = onPress
        #if DEBUG
        // The scheme argument is off unless someone ticks it. The returned
        // status is what a real registration error returns, so Settings and
        // the menu use their normal notice.
        if HotkeyFailureSimulation.isEnabled(arguments: ProcessInfo.processInfo.arguments) {
            unregisterHotKeyOnly()
            log.error("Simulated hotkey registration failure status=\(HotkeyFailureSimulation.status, privacy: .public)")
            return OSStatus(HotkeyFailureSimulation.status)
        }
        #endif
        if handler == nil {
            var spec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            // The handler has to sit on the same target RegisterEventHotKey
            // notifies. The dispatcher still receives the key while another
            // app is frontmost.
            let installed = InstallEventHandler(
                GetEventDispatcherTarget(),
                gridBackHotKeyCallback,
                1,
                &spec,
                Unmanaged.passUnretained(target).toOpaque(),
                &handler
            )
            if installed != noErr {
                log.error("InstallEventHandler failed: \(Int(installed), privacy: .public)")
                return installed
            }
            log.info("InstallEventHandler ok on event dispatcher target")
        }

        unregisterHotKeyOnly()
        let identity = EventHotKeyID(signature: signature, id: hotKeyID)
        // A function key such as F4 may register with no modifiers.
        let status = RegisterEventHotKey(
            UInt32(chord.keyCode),
            chord.carbonModifiers,
            identity,
            GetEventDispatcherTarget(),
            0,
            &hotKey
        )
        if status != noErr {
            log.error("RegisterEventHotKey failed: \(Int(status), privacy: .public) keyCode=\(chord.keyCode, privacy: .public) modifiers=\(chord.carbonModifiers, privacy: .public)")
            hotKey = nil
        } else {
            log.info("RegisterEventHotKey ok keyCode=\(chord.keyCode, privacy: .public) modifiers=\(chord.carbonModifiers, privacy: .public)")
        }
        return status
    }

    func unregister() {
        unregisterHotKeyOnly()
    }

    private func unregisterHotKeyOnly() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
    }

    deinit {
        unregisterHotKeyOnly()
        if let handler {
            RemoveEventHandler(handler)
        }
    }
}

private final class HotKeyTarget {
    var onPress: () -> Void = {}
}

private func gridBackHotKeyCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        Logger(subsystem: "com.jimmythefallony.GridBack", category: "hotkey")
            .error("Hotkey callback missing event or user data")
        return OSStatus(eventNotHandledErr)
    }
    let target = Unmanaged<HotKeyTarget>.fromOpaque(userData).takeUnretainedValue()
    var identity = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        // Swift imports Carbon's ByteCount parameter as Int.
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identity
    )
    let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "hotkey")
    if status != noErr {
        log.error("GetEventParameter failed: \(Int(status), privacy: .public)")
        return status
    }
    log.info("Hotkey pressed signature=\(identity.signature, privacy: .public) id=\(identity.id, privacy: .public)")
    // The system folder prompt blocks the main queue. A press queued now would
    // open the grid by itself when the prompt closes, so it is dropped.
    if FolderPromptHotkey.action(systemPromptWaiting: FolderAccessRead.isWaitingForSystemPrompt) == .drop {
        return noErr
    }
    // Start the open interval here, before the hop to the main thread, and
    // only when the grid is closed. A press that closes the grid does not.
    GridOpenTrace.shared.hotkeyArrived()
    DispatchQueue.main.async {
        target.onPress()
    }
    return noErr
}
