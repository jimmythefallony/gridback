import AppKit
import GridBackCore
import os

@main
final class AppDelegate: NSObject, NSApplicationDelegate, GridBackUIDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private let overlay = OverlayController()
    private let folderAccess = FolderExplainerController()
    private let folderSettings = FolderSettingsController()
    private let settings = SettingsWindowController()
    private let loginItem = LoginItemModel(service: SystemLoginItemService())
    private var menuBar: MenuBarController?
    private var keyMonitor: Any?
    private let model = GridBackModel.shared
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "app")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let policyBefore = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.accessory)
        // Login and a normal launch stay in the menu bar. The grid opens only from the menu or the shortcut.
        log.info("Launch policy before=\(policyBefore.rawValue, privacy: .public) after=\(NSApp.activationPolicy().rawValue, privacy: .public)")
        MainMenu.install()
        model.delegate = self
        overlay.attach(model: model)
        folderAccess.attach(model: model, overlay: overlay)
        folderSettings.attach(
            model: model,
            overlay: overlay,
            explainer: folderAccess,
            settingsOpen: { [weak self] in self?.settings.isVisible == true }
        )
        settings.onNeedsRefresh = { [weak self] in
            self?.folderSettings.settingsBecameKey()
        }
        folderSettings.start()
        GridOpenTrace.prepare()
        let menu = MenuBarController(model: model)
        menuBar = menu
        installKeyMonitor()
        model.start()
        folderAccess.considerCurrentWallpaper()
        log.info("Hotkey status \(self.model.hotkeyFailure ?? "registered", privacy: .public)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        Issue4Log.stopSampler()
    }

    func gridBackShowOverlay() {
        folderAccess.gridOpened()
        overlay.show()
        folderSettings.gridDidOpen()
    }

    func gridBackHideOverlay() {
        _ = folderAccess.gridClosed()
        // Hiding the app here cuts the fade off, so it waits until the windows are gone.
        overlay.hide { [weak self] in
            guard let self else { return }
            if !self.settings.isVisible && !self.folderAccess.isVisible {
                NSApp.hide(nil)
            }
        }
    }

    func gridBackShowSettings() {
        settings.show(model: model, loginItem: loginItem)
    }

    func gridBackDragEnded() {
        folderAccess.dragEnded()
    }

    func gridBackOfferFolderExplainer() {
        folderSettings.offerCurrent()
    }

    func gridBackOpenPrivacySettings() {
        PrivacySettingsLink.open()
    }

    private func installKeyMonitor() {
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .leftMouseUp]
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if event.type == .flagsChanged {
                Issue4Log.flagsChanged(code: event.keyCode, timestamp: event.timestamp)
                return event
            }
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                Issue4Log.mouse(
                    down: event.type == .leftMouseDown,
                    window: event.window,
                    timestamp: event.timestamp,
                    event: event
                )
                return event
            }
            Issue4Log.keyDown(
                place: "local",
                code: event.keyCode,
                timestamp: event.timestamp,
                dragActive: self.model.heldDrag.isActive
            )
            if event.keyCode == SearchKeyRouting.escapeKeyCode, Issue4Log.spikeActive {
                Issue4Log.noteSpikeEscape()
                return nil
            }
            if self.settings.consumeRecordingKey(event) {
                return nil
            }
            let modifiers = KeyModifiers(eventFlags: event.modifierFlags)
            let quitFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if self.model.takeQuitChord(
                characters: event.charactersIgnoringModifiers ?? "",
                modifiers: KeyModifiers(eventFlags: quitFlags),
                at: event.timestamp,
                windowIsKey: NSApp.keyWindow != nil,
                isRepeat: event.isARepeat
            ) {
                return nil
            }
            let characters = event.characters ?? ""
            if self.searchFieldIsEditing {
                let action = SearchKeyRouting.action(
                    keyCode: event.keyCode,
                    characters: characters,
                    modifiers: modifiers,
                    isSearching: self.model.isSearching,
                    columns: self.model.layout.metrics.columns
                )
                switch action {
                case .startOrAppend, .backspace:
                    return event
                default:
                    break
                }
            }
            if self.model.handleKeyDown(keyCode: event.keyCode, characters: characters, modifiers: modifiers) {
                return nil
            }
            return event
        }
    }

    /// The search pill uses a text field. While it is focused, letters and
    /// delete belong to that field so the cursor stays in sync.
    private var searchFieldIsEditing: Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }
}
