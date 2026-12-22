import AppKit
import Combine
import GridBackCore
import os
import SwiftUI

/// Owns the four toolbar tabs. The window title follows the selected tab.
private final class SettingsTabsController: NSTabViewController {
    var onSelect: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar
        // The window title follows this controller. Child hosting controllers
        // start with no title, and a nil child title becomes "Untitled".
        canPropagateSelectedChildViewControllerTitle = false
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        applySelectedTitle()
        onSelect?()
    }

    /// Names the window after the selected tab, including the first tab before it is clicked.
    func applySelectedTitle() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return }
        let label = tabViewItems[selectedTabViewItemIndex].label
        guard !label.isEmpty else { return }
        title = label
        view.window?.title = label
    }
}

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var model: GridBackModel?
    private var loginItem: LoginItemModel?
    private var monitor: Any?
    private var settingsWindow: NSWindow?
    private var tabsController: SettingsTabsController?
    private var modelChange: AnyCancellable?
    private var loginChange: AnyCancellable?
    private var fitting = false
    private let chrome = SettingsChrome()
    /// Settings became key, or was shown again. The folder line refreshes from here, not from the view.
    var onNeedsRefresh: (() -> Void)?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "settings")

    /// `sectionID` switches to the tab that holds that section.
    /// Nil leaves the current tab alone.
    func show(model: GridBackModel, loginItem: LoginItemModel, sectionID: String? = nil) {
        self.model = model
        self.loginItem = loginItem
        loginItem.refresh()
        model.refreshLaunchpadImportAvailability()
        chrome.reveal(sectionID)
        if settingsWindow == nil {
            let window = makeWindow(model: model, loginItem: loginItem)
            settingsWindow = window
            observeContentSize(model: model, loginItem: loginItem)
        }
        selectTab(chrome.tab)
        tabsController?.applySelectedTitle()
        fitToScreen()
        NSApp.unhide(nil)
        // Cooperative activate() is sometimes declined for an accessory app, so
        // this normal-level window would stay behind the frontmost app. The
        // grid uses the same call.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.center()
        fitToScreen()
        settingsWindow?.makeKeyAndOrderFront(nil)
        tabsController?.applySelectedTitle()
        onNeedsRefresh?()
        logShowFront(pass: "now")
        DispatchQueue.main.async { [weak self] in
            // The tab toolbar is in place after the first layout, so measure again.
            self?.tabsController?.applySelectedTitle()
            self?.fitToScreen()
            self?.logShowFront(pass: "next")
        }
    }

    /// Native Settings tabs: a symbol and a one-word label in the window toolbar.
    private func makeWindow(model: GridBackModel, loginItem: LoginItemModel) -> NSWindow {
        let tabs = SettingsTabsController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = false
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            tabs.transitionOptions = []
        }
        for tab in SettingsTab.allCases {
            let hosting = NSHostingController(
                rootView: SettingsTabView(tab: tab, model: model, loginItem: loginItem)
            )
            hosting.title = tab.title
            hosting.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: hosting)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            item.identifier = tab.rawValue
            tabs.addTabViewItem(item)
        }
        tabs.onSelect = { [weak self] in
            self?.tabSelectionChanged()
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.title = SettingsTab.general.title
        tabs.applySelectedTitle()
        window.isReleasedWhenClosed = false
        window.delegate = self
        // A floating window would cover System Settings after the privacy link.
        window.level = .normal
        window.acceptsMouseMovedEvents = true
        tabsController = tabs
        return window
    }

    /// A toolbar click changes the tab. Record it, title the window, and fit the height.
    private func tabSelectionChanged() {
        guard let tabsController,
              SettingsTab.allCases.indices.contains(tabsController.selectedTabViewItemIndex) else { return }
        let tab = SettingsTab.allCases[tabsController.selectedTabViewItemIndex]
        chrome.select(tab)
        tabsController.applySelectedTitle()
        fitToScreen()
    }

    /// Menu items and error notices set the tab. This does not write the toolbar selection by hand.
    private func selectTab(_ tab: SettingsTab) {
        guard let index = SettingsTab.allCases.firstIndex(of: tab) else { return }
        tabsController?.selectedTabViewItemIndex = index
        tabsController?.applySelectedTitle()
    }

    /// A note appearing or disappearing changes the tab's height.
    private func observeContentSize(model: GridBackModel, loginItem: LoginItemModel) {
        modelChange = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.fitToScreen()
            }
        }
        loginChange = loginItem.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.fitToScreen()
            }
        }
    }

    /// Sizes the window to the selected tab, and keeps it on screen.
    private func fitToScreen() {
        guard let window = settingsWindow, !fitting else { return }
        fitting = true
        defer { fitting = false }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        let titleBar = Double(window.frameRect(forContentRect: .zero).height)
        let preferred = measuredContentHeight()
        // Without a screen, keep the measured height. A real screen can make it shorter.
        let usableHeight = screen.map { Double($0.visibleFrame.height) }
            ?? (preferred + titleBar + SettingsFrame.screenMargin)
        let height = SettingsFrame.contentHeight(
            usableHeight: usableHeight,
            titleBarHeight: titleBar,
            preferred: preferred
        )
        let top = window.frame.maxY
        window.setContentSize(NSSize(
            width: CGFloat(SettingsFrame.contentWidth),
            height: CGFloat(height)
        ))
        var frame = window.frame
        // Keep the top edge still when the tab's height changes.
        if window.isVisible {
            frame.origin.y = top - frame.height
        }
        guard let visible = screen?.visibleFrame else {
            if frame != window.frame {
                window.setFrame(frame, display: window.isVisible)
            }
            return
        }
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

    /// Ideal height of the selected tab, including the quit note when it is showing.
    private func measuredContentHeight() -> Double {
        guard let model, let loginItem else { return SettingsFrame.preferredContentHeight }
        let measure = NSHostingView(
            rootView: SettingsTabView(
                tab: chrome.tab,
                model: model,
                loginItem: loginItem,
                refreshesOnAppear: false
            )
            .fixedSize(horizontal: false, vertical: true)
        )
        measure.frame = NSRect(x: 0, y: 0, width: CGFloat(SettingsFrame.contentWidth), height: 10)
        measure.layoutSubtreeIfNeeded()
        let height = Double(measure.fittingSize.height)
        if height > 80 {
            return height
        }
        return SettingsFrame.preferredContentHeight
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
        tabsController?.applySelectedTitle()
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
