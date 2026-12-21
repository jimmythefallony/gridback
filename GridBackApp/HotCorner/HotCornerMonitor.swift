import AppKit
import Foundation
import GridBackCore

/// Watches the pointer with mouse-moved monitors. No Accessibility, no polling.
///
/// Global monitors see movement while another app is frontmost. Local monitors
/// see movement while GridBack is active. Neither monitor swallows the event.
/// When the chosen corner is Off, both monitors are removed.
final class HotCornerMonitor {
    private let timing = DispatchHotCornerTiming()
    private let machine: HotCornerStateMachine
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var keyWindowObserver: NSObjectProtocol?
    private var onTrigger: () -> Void = {}

    init() {
        machine = HotCornerStateMachine(timing: timing)
        machine.isSuppressed = { HotCornerMonitor.frontmostAppIsFullscreen }
        machine.onTrigger = { [weak self] in
            self?.onTrigger()
        }
    }

    func apply(corner: HotCorner, onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        machine.corner = corner
        machine.displays = Self.displayFrames()
        if corner == .off {
            tearDown()
            machine.reset()
            return
        }
        startIfNeeded()
        machine.reevaluate()
    }

    func tearDown() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let keyWindowObserver {
            NotificationCenter.default.removeObserver(keyWindowObserver)
            self.keyWindowObserver = nil
        }
        timing.cancelDwell()
        machine.reset()
    }

    deinit {
        tearDown()
    }

    private func startIfNeeded() {
        enableMouseMovedEvents()
        if globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                self?.handleMove()
            }
        }
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                self?.handleMove()
                return event
            }
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshDisplays()
            }
        }
        if keyWindowObserver == nil {
            keyWindowObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.enableMouseMovedEvents()
            }
        }
    }

    private func handleMove() {
        let location = NSEvent.mouseLocation
        machine.pointerMoved(to: ScreenPoint(x: location.x, y: location.y))
    }

    private func refreshDisplays() {
        machine.displays = Self.displayFrames()
        machine.reevaluate()
    }

    /// Local mouse-moved events are only generated for windows that ask for them.
    private func enableMouseMovedEvents() {
        for window in NSApp.windows {
            window.acceptsMouseMovedEvents = true
        }
    }

    private static func displayFrames() -> [ScreenRect] {
        NSScreen.screens.map { screen in
            let frame = screen.frame
            return ScreenRect(
                x: frame.origin.x,
                y: frame.origin.y,
                width: frame.size.width,
                height: frame.size.height
            )
        }
    }

    /// Native fullscreen hides the menu bar and Dock. This needs no extra permission.
    private static var frontmostAppIsFullscreen: Bool {
        NSApp.currentSystemPresentationOptions.contains(.fullScreen)
    }
}

/// Main-queue clock and a single cancellable dwell. Not a repeating timer.
private final class DispatchHotCornerTiming: HotCornerTiming {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private var work: DispatchWorkItem?

    func scheduleDwell(after delay: TimeInterval, fire: @escaping () -> Void) {
        cancelDwell()
        let item = DispatchWorkItem(block: fire)
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancelDwell() {
        work?.cancel()
        work = nil
    }
}

/// Reads the Dock hot-corner preferences. Never writes them, and never restarts Dock.
enum DockHotCornerReader {
    static func values(for corner: HotCorner) -> (action: Int?, modifier: Int?) {
        guard let actionKey = corner.dockCornerKey,
              let modifierKey = corner.dockModifierKey,
              let defaults = UserDefaults(suiteName: "com.apple.dock") else {
            return (nil, nil)
        }
        return (intValue(defaults.object(forKey: actionKey)), intValue(defaults.object(forKey: modifierKey)))
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }
}
