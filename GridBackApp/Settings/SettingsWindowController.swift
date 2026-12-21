import AppKit
import GridBackCore
import os
import SwiftUI

final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    private var model: GridBackModel?
    private var monitor: Any?
    private var settingsWindow: NSWindow?
    private var settingsToolbar: NSToolbar?
    private let chrome = SettingsChrome()
    /// Settings became key, or was shown again. The folder line refreshes from here, not from the view.
    var onNeedsRefresh: (() -> Void)?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "settings")

    /// `sectionID` switches to the tab that holds that section and scrolls it into view.
    /// Nil leaves the current tab alone.
    func show(model: GridBackModel, loginItem: LoginItemModel, sectionID: String? = nil) {
        self.model = model
        loginItem.refresh()
        model.refreshLaunchpadImportAvailability()
        chrome.reveal(sectionID)
        if settingsWindow == nil {
            let hosting = NSHostingController(
                rootView: SettingsView(model: model, loginItem: loginItem, chrome: chrome)
            )
            let window = NSWindow(contentViewController: hosting)
            window.title = String(localized: "GridBack Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            // A floating window would cover System Settings after the privacy link.
            window.level = .normal
            window.acceptsMouseMovedEvents = true
            installToolbar(on: window)
            settingsWindow = window
        }
        applyToolbarSelection()
        fitToScreen()
        NSApp.unhide(nil)
        // Cooperative activate() is sometimes declined for an accessory app, so
        // this normal-level window would stay behind the frontmost app. The
        // grid uses the same call.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.center()
        fitToScreen()
        settingsWindow?.makeKeyAndOrderFront(nil)
        onNeedsRefresh?()
        logShowFront(pass: "now")
        DispatchQueue.main.async { [weak self] in
            self?.logShowFront(pass: "next")
        }
    }

    /// Preference-style toolbar: a symbol and a one-word label for each tab.
    /// The items are centered, and only one is selected.
    private func installToolbar(on window: NSWindow) {
        let toolbar = NSToolbar(identifier: "GridBackSettings")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        settingsToolbar = toolbar
        chrome.onTabChange = { [weak self] _ in
            // After the current AppKit event. A selection change inside a toolbar
            // click is what was quitting the app.
            DispatchQueue.main.async {
                self?.applyToolbarSelection()
            }
        }
        applyToolbarSelection()
    }

    private func applyToolbarSelection() {
        settingsToolbar?.selectedItemIdentifier = NSToolbarItem.Identifier(chrome.tab.rawValue)
    }

    @objc private func selectTab(_ sender: NSToolbarItem) {
        guard let tab = SettingsTab(rawValue: sender.itemIdentifier.rawValue) else { return }
        let chosen = tab
        DispatchQueue.main.async { [weak self] in
            self?.chrome.select(chosen)
        }
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        let image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: nil)
        image?.isTemplate = true
        item.image = image
        item.label = tab.title
        item.paletteLabel = tab.title
        item.target = self
        item.action = #selector(selectTab(_:))
        // The label is the accessible name. NSToolbarItem has no identifier setter.
        return item
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    /// Keeps the window within the usable screen. A tall screen stays at the preferred size.
    private func fitToScreen() {
        guard let window = settingsWindow else { return }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        let titleBar = Double(window.frameRect(forContentRect: .zero).height)
        // Without a screen, keep the preferred height. A real screen can make it shorter.
        let usableHeight = screen.map { Double($0.visibleFrame.height) }
            ?? (SettingsFrame.preferredContentHeight + titleBar + SettingsFrame.screenMargin)
        let height = SettingsFrame.contentHeight(usableHeight: usableHeight, titleBarHeight: titleBar)
        chrome.contentHeight = CGFloat(height)
        window.setContentSize(NSSize(
            width: CGFloat(SettingsFrame.contentWidth),
            height: CGFloat(height)
        ))
        guard let visible = screen?.visibleFrame else { return }
        var frame = window.frame
        if frame.maxX > visible.maxX {
            frame.origin.x -= frame.maxX - visible.maxX
        }
        if frame.minX < visible.minX {
            frame.origin.x = visible.minX
        }
        if frame.maxY > visible.maxY {
            frame.origin.y -= frame.maxY - visible.maxY
        }
        if frame.minY < visible.minY {
            frame.origin.y = visible.minY
        }
        if frame != window.frame {
            window.setFrame(frame, display: window.isVisible)
        }
    }

    /// Local only. Nothing here is sent off the Mac.
    private func logShowFront(pass: String) {
        let active = NSApp.isActive
        let key = settingsWindow?.isKeyWindow == true
        log.info("Settings front pass=\(pass, privacy: .public) appActive=\(active, privacy: .public) keyWindow=\(key, privacy: .public)")
    }

    var isVisible: Bool {
        settingsWindow?.isVisible == true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        onNeedsRefresh?()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        fitToScreen()
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    private func stopRecording() {
        monitor.map { NSEvent.removeMonitor($0) }
        monitor = nil
        model?.cancelShortcutRecording()
    }

    /// Called from the app-wide key monitor while the settings window is key.
    func consumeRecordingKey(_ event: NSEvent) -> Bool {
        ShortcutRecorder(
            isRecording: { [weak model] in model?.isRecordingShortcut == true },
            surfaceIsKey: { [weak self] in self?.settingsWindow?.isKeyWindow == true },
            onCancel: { [weak self] in self?.stopRecording() },
            onAdopt: { [weak model] chord in model?.tryAdoptShortcut(chord) },
            onReject: { [weak model] rejection in model?.noteShortcutRejection(rejection) }
        ).consume(event)
    }
}

/// Opens one System Settings pane. If that pane cannot be opened, System Settings itself is opened.
enum SystemSettingsOpener {
    static func open(_ pane: SystemSettingsPane) {
        for url in SystemSettingsLink.candidateURLs(for: pane) {
            if NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}

/// Opens Files & Folders. If that pane cannot be opened, Security is opened instead.
enum PrivacySettingsLink {
    static let filesAndFolders = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
    static let security = "x-apple.systempreferences:com.apple.preference.security"

    static func open() {
        if let files = URL(string: filesAndFolders), NSWorkspace.shared.open(files) {
            return
        }
        if let security = URL(string: security) {
            NSWorkspace.shared.open(security)
        }
    }
}

/// Keeps the Settings line in step with the current wallpaper.
/// A quiet read runs only for Allowed and Not allowed, off the main thread, and never for a folder
/// that has not been asked. That is what keeps the system prompt from appearing on its own.
/// The same read runs when the grid opens and when the app becomes active, with Settings closed.
final class FolderSettingsController {
    private weak var model: GridBackModel?
    private weak var overlay: OverlayController?
    private weak var explainer: FolderExplainerController?
    private var settingsOpen: () -> Bool = { false }
    private var picture: FolderAccessPicture?
    private var volumeKind = FolderVolumeKind.none
    private var denial = FolderDenialCache()
    private var probeWork: DispatchWorkItem?
    private var retryWork: DispatchWorkItem?
    private var probeInFlight = false
    private var probeAgain = false
    private var probeAgainIsRetry = false
    private var retriesUsed = 0
    private var refreshTicket = 0
    private var watcher: DirectoryWatcher?
    private var desktopObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "folder-access")

    private static let probeDelay: TimeInterval = 0.5

    deinit {
        probeWork?.cancel()
        retryWork?.cancel()
        watcher?.stop()
        if let desktopObserver {
            DistributedNotificationCenter.default().removeObserver(desktopObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    func attach(
        model: GridBackModel,
        overlay: OverlayController,
        explainer: FolderExplainerController,
        settingsOpen: @escaping () -> Bool
    ) {
        self.model = model
        self.overlay = overlay
        self.explainer = explainer
        self.settingsOpen = settingsOpen
    }

    /// Classifies the current wallpaper once. A quiet read waits for a later trigger.
    func start() {
        guard desktopObserver == nil else { return }
        desktopObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.desktop"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.wallpaperChanged()
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.appBecameActive()
        }
        let store = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store", isDirectory: true)
        let watcher = DirectoryWatcher()
        watcher.start(paths: [store.path]) { [weak self] in
            self?.wallpaperChanged()
        }
        self.watcher = watcher
        refreshLine()
    }

    func settingsBecameKey() {
        refreshLine()
        scheduleProbe()
    }

    /// The grid is opening. The plain fill is already up. This only re-checks a folder
    /// that was already allowed or refused, then lets the open grid fade if that answer changed.
    func gridDidOpen() {
        beginCycle()
        refreshLine()
        scheduleProbe()
    }

    private func appBecameActive() {
        // Opening the grid activates the app. That activation is not a new cycle,
        // so it must not cancel the one retry the open already scheduled.
        if model?.isOverlayVisible != true {
            beginCycle()
        }
        refreshLine()
        scheduleProbe()
    }

    /// A new open or activation gets its own single retry. A retry that is still waiting is dropped.
    private func beginCycle() {
        retryWork?.cancel()
        retryWork = nil
        retriesUsed = 0
    }

    func offerCurrent() {
        guard let picture else { return }
        explainer?.offer(place: picture.place, path: picture.path, volumeKind: volumeKind)
    }

    private func wallpaperChanged() {
        refreshLine()
        scheduleProbe()
    }

    private func refreshLine() {
        refreshTicket += 1
        let ticket = refreshTicket
        let workspacePath = currentWorkspacePath()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let resolved = Self.resolve(workspacePath)
            DispatchQueue.main.async {
                guard let self, self.refreshTicket == ticket else { return }
                self.apply(resolved)
            }
        }
    }

    /// Coalesces a burst of triggers, then allows one read at a time.
    private func scheduleProbe() {
        probeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.beginProbe()
        }
        probeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.probeDelay, execute: work)
    }

    private func beginProbe(retry: Bool = false) {
        guard !probeInFlight else {
            probeAgain = true
            if retry {
                probeAgainIsRetry = true
            }
            return
        }
        probeInFlight = true
        let workspacePath = currentWorkspacePath()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let resolved = Self.resolve(workspacePath)
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply(resolved)
                // An in-flight system prompt already has the main thread. Wait, and do not start a second read.
                guard !FolderAccessRead.isWaitingForSystemPrompt else {
                    self.probeAgain = true
                    self.endProbe()
                    return
                }
                guard let picture = self.picture,
                      let status = self.model?.folderAccessStatus,
                      FolderAccessRecheck.eligible(status, settingsOpen: self.settingsOpen()) else {
                    self.endProbe()
                    return
                }
                let path = picture.path
                let place = picture.place
                FolderAccessRead.start(path: path, place: place) { [weak self] granted in
                    self?.completeProbe(granted: granted, path: path, place: place, retry: retry)
                }
            }
        }
    }

    private func completeProbe(granted: Bool, path: String, place: WallpaperPathPlace, retry: Bool) {
        defer { endProbe() }
        guard picture?.path == path, picture?.place == place, let model else { return }
        let before = model.folderAccessStatus
        let decision: FolderAccessDecision = granted ? .tryRead : .fallback
        let line = FolderAccessLog.line(place: place, decision: decision)
        self.log.info("\(line, privacy: .public)")
        // A failed read of an allowed place is not stored yet. The one later read
        // can still succeed, and storing the failure would drop the grant.
        let holdFailure = !granted && !retry && FolderAccessRecheck.shouldRetry(
            status: before,
            readSucceeded: false,
            retriesUsed: retriesUsed
        )
        if !holdFailure {
            denial = model.applyFolderRecheck(
                succeeded: granted,
                place: place,
                path: path,
                denial: denial
            )
        }
        let status = model.folderAccessStatus
        if model.isOverlayVisible, retry || status != before {
            overlay?.refreshPictureAfterAccessChange()
        } else if granted, !model.isOverlayVisible {
            overlay?.preparePictureForNextOpen()
        }
        // The later read is not itself retried.
        guard !retry, FolderAccessRecheck.shouldRetry(
            status: before,
            readSucceeded: granted,
            retriesUsed: retriesUsed
        ) else {
            return
        }
        retriesUsed += 1
        scheduleRetry()
    }

    /// One more read, about a second later. macOS can hand the grant over after the first one.
    private func scheduleRetry() {
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.beginProbe(retry: true)
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + FolderAccessRecheck.retryDelay, execute: work)
    }

    private func endProbe() {
        probeInFlight = false
        guard probeAgain else { return }
        let retry = probeAgainIsRetry
        probeAgain = false
        probeAgainIsRetry = false
        if retry {
            beginProbe(retry: true)
        } else {
            scheduleProbe()
        }
    }

    private func apply(_ resolved: (picture: FolderAccessPicture?, volumeKind: FolderVolumeKind)) {
        picture = resolved.picture
        volumeKind = resolved.volumeKind
        model?.noteFolderSubject(place: resolved.picture?.place, volumeKind: resolved.volumeKind)
    }

    private func currentWorkspacePath() -> String? {
        guard let screen = PrimaryDisplay.screen() else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path
    }

    /// The store file and the volume list. The wallpaper image itself is not opened.
    private static func resolve(_ workspacePath: String?) -> (picture: FolderAccessPicture?, volumeKind: FolderVolumeKind) {
        let choice = WallpaperStoreReader.load().choice
        let storePaths = choice.map { candidate in
            candidate.imageCandidates.isEmpty
                ? (candidate.imageFilePath.map { [$0] } ?? [])
                : candidate.imageCandidates
        } ?? []
        let picture = FolderAccessTarget.picture(
            provider: choice?.provider,
            isFolder: choice?.isFolder ?? false,
            storePaths: storePaths,
            workspacePath: workspacePath
        )
        let kind = picture.map { FolderVolumeKindProbe.kind(path: $0.path) } ?? .none
        return (picture, kind)
    }
}
