import AppKit
import Foundation
import GridBackCore
import os
import UniformTypeIdentifiers

protocol GridBackUIDelegate: AnyObject {
    func gridBackShowOverlay()
    func gridBackHideOverlay()
    func gridBackShowSettings(sectionID: String?)
    func gridBackDragEnded()
    func gridBackOfferFolderExplainer()
    func gridBackOpenPrivacySettings()
    func gridBackOfferFirstRunHint()
    func gridBackHotkeyPressed()
}

/// Main-thread coordinator for the menu bar, overlay, catalog, and saved layout.
final class GridBackModel: ObservableObject {
    static let shared = GridBackModel()

    @Published private(set) var layout: Layout
    @Published private(set) var appsByID: [String: AppRecord] = [:]
    @Published private(set) var searchQuery = ""
    @Published private(set) var currentPage = 0
    @Published private(set) var openFolderID: String?
    /// App VoiceOver should move to after a folder turns back into that app.
    @Published private(set) var voiceOverAppID: String?
    @Published private(set) var voiceOverFocusToken = 0
    @Published private(set) var folderCloseRequest = 0
    private var folderCloseInFlight = false
    @Published private(set) var selectedResultIndex = 0
    @Published private(set) var isOverlayVisible = false
    /// Icon-page zoom. Search, Settings, and the folder explainer keep reading `isOverlayVisible`.
    @Published private(set) var fadePhase: GridFade.Phase = .closed
    /// Set before a launch so the close that follows, including one started by
    /// another app becoming active, uses the short fade. Consumed by that close.
    private(set) var closeStyle = GridFade.CloseStyle.mirror
    @Published private(set) var launchError: String?
    @Published private(set) var shortcut: ShortcutChord
    @Published private(set) var pressedID: String?
    @Published var heldDrag = HeldDrag() {
        didSet {
            if oldValue.isActive, !heldDrag.isActive, !pointerDragActive {
                delegate?.gridBackDragEnded()
            }
        }
    }
    /// Carbon status for the shortcut in use. Nil until registration has been attempted.
    /// A warning is shown only when this is a real error.
    @Published private(set) var hotkeyRegistrationStatus: Int32?
    /// Updated from NSWorkspace via key-value observing. Not polled.
    @Published private(set) var voiceOverEnabled = false
    private var voiceOverObservation: NSKeyValueObservation?
    @Published private(set) var persistenceWarning: String?
    @Published private(set) var isRecordingShortcut = false
    @Published private(set) var shortcutStatus: String?
    @Published private(set) var isScanning = true
    @Published private(set) var iconImages: [String: NSImage] = [:]
    /// Shown after the first Command-Q while a GridBack window is key.
    @Published private(set) var quitNote: String?
    /// Bumps on each arm so the note can fade again.
    @Published private(set) var quitNoteID = 0
    /// Menu bar and Dock space taken from the screen's visible frame. Zero on
    /// an edge means that edge is not reserved, including an auto-hidden Dock.
    @Published private(set) var screenReserve = ScreenReserve.none
    /// Foreground ink for the open grid. The overlay sets this with the backdrop.
    @Published private(set) var ink: Ink = .light
    /// True when the backdrop is a photo or an Aerial frame, rather than a flat fill.
    @Published private(set) var backdropIsPicture = false
    /// Trackpad tick when a folder drop becomes ready. On until a saved layout turns it off.
    @Published private(set) var folderDropHaptic = true
    /// The Settings line for the current wallpaper folder. The view only reads this.
    @Published private(set) var folderAccessStatus: FolderAccessStatus = .notNeeded
    @Published private(set) var folderAccessPlace: WallpaperPathPlace?
    @Published private(set) var folderAccessVolumeKind = FolderVolumeKind.none
    /// False until the current wallpaper has been classified. The view stays blank until then.
    @Published private(set) var folderAccessReady = false
    /// True while Apple's folder prompt is waiting, so the Settings button is not pressed again.
    @Published private(set) var folderAccessBusy = false
    /// Settings shows this for the old Launchpad layout. Unchecked until Settings asks.
    @Published private(set) var launchpadImportAvailability: LaunchpadImportAvailability = .unchecked
    /// Chosen hot corner. Off until the person picks one in Settings.
    @Published private(set) var hotCorner: HotCorner
    /// Shown in Settings when macOS already uses the chosen corner. Does not block the choice.
    @Published private(set) var hotCornerConflictNote: String?
    /// Four- or five-finger trackpad pinch. Off until Settings turns it on.
    @Published private(set) var trackpadPinchEnabled: Bool

    weak var delegate: GridBackUIDelegate?

    private let store: PersistenceStore
    /// Places the explainer has offered, and places whose read was allowed. Kept across layout saves.
    private var explainer = FolderExplainerSession()
    /// A pointer drag that lives in the grid view, separate from a held folder drag.
    private var pointerDragActive = false
    private let catalog = AppCatalog()
    private let launcher = AppLauncher()
    private let hotkey = GlobalHotkeyCenter()
    private let hotCornerMonitor = HotCornerMonitor()
    private let trackpadPinchMonitor = TrackpadPinchMonitor()
    private let watcher = DirectoryWatcher()
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "app")
    private var hasSavedLayout = false
    private var persistEnabled = true
    /// True when `state.json` was already on disk at launch, including a file that had to be set aside.
    private var hadStateFile = false
    /// Set when the first-launch question is answered, then written into `state.json`.
    private var launchpadImportAsked = false
    /// Nil when an older file had no hint flag. False on a brand-new install until the tip is shown.
    private var firstRunHintShown: Bool?
    private var launchedAt = Date()
    /// True until the first layout decision, which is the only moment the Launchpad question can appear.
    private var awaitingImportDecision = false
    private var hintScheduleArmed = false
    private var didStart = false
    private var scanInFlight = false
    private var scanQueued = false
    private var launchErrorTicket = 0
    private var quitConfirmation = QuitConfirmation()
    private var quitNoteTicket = 0

    var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var searchResults: [AppRecord] {
        let ordered = layout.orderedIDs.compactMap { appsByID[$0] }
        return SearchMatcher.filter(ordered, query: searchQuery)
    }

    private var shortcutDecision: ShortcutNotices.Decision {
        ShortcutNotices.decide(
            display: shortcut.displayString,
            registrationStatus: hotkeyRegistrationStatus,
            voiceOverEnabled: voiceOverEnabled,
            usesControlAndOption: shortcut.usesControlAndOption
        )
    }

    var hotkeyFailure: String? {
        shortcutDecision.registrationFailure
    }

    var voiceOverShortcutNote: String? {
        shortcutDecision.voiceOverNote
    }

    var shortcutMenuTitle: String {
        shortcutDecision.menuTitle
    }

    /// The line under the shortcut in the menu. Nil when there is nothing extra to say.
    /// A failed shortcut wins over the VoiceOver note. The menu item opens Settings.
    var shortcutMenuNotice: String? {
        shortcutDecision.menuNotice.title
    }

    init(store: PersistenceStore? = nil) {
        let resolved = store ?? PersistenceStore(directoryURL: GridBackModel.supportDirectory())
        self.store = resolved
        hotCorner = HotCorner.load()
        trackpadPinchEnabled = TrackpadPinchSetting.load()
        switch GridBackModel.loadInitial(from: resolved) {
        case .loaded(let state):
            layout = state.layout
            shortcut = state.shortcut
            explainer = FolderExplainerSession(
                asked: state.askedLocations,
                granted: state.grantedLocations,
                denied: state.deniedLocations
            )
            folderDropHaptic = state.folderDropHaptic
            launchpadImportAsked = state.launchpadImportAsked
            hasSavedLayout = true
            hadStateFile = true
            firstRunHintShown = state.firstRunHintShown
        case .missing:
            layout = Layout(pages: [], metrics: .classic)
            shortcut = .default
            hadStateFile = false
            firstRunHintShown = false
        case .failed(let message, let allowSave):
            layout = Layout(pages: [], metrics: .classic)
            shortcut = .default
            persistenceWarning = message
            persistEnabled = allowSave
            hadStateFile = true
        }
    }

    func updateScreenReserve(_ reserve: ScreenReserve) {
        guard reserve != screenReserve else { return }
        screenReserve = reserve
    }

    var folderAsked: Set<WallpaperPathPlace> { explainer.asked }
    var folderGranted: Set<WallpaperPathPlace> { explainer.granted }
    var folderDenied: Set<WallpaperPathPlace> { explainer.denied }
    var folderDragActive: Bool { heldDrag.isActive || pointerDragActive }

    func setPointerDragActive(_ active: Bool) {
        guard active != pointerDragActive else { return }
        let wasDragging = folderDragActive
        pointerDragActive = active
        if wasDragging, !folderDragActive {
            delegate?.gridBackDragEnded()
        }
    }

    func noteFolderWallpaper(
        place: WallpaperPathPlace,
        volumeKind: FolderVolumeKind,
        gridClosed: Bool,
        dragActive: Bool
    ) -> FolderExplainerStep {
        explainer.note(place: place, volumeKind: volumeKind, gridClosed: gridClosed, dragActive: dragActive)
    }

    func folderExplainerGridOpened() -> FolderExplainerStep {
        explainer.gridOpened()
    }

    func clearFolderExplainer() -> FolderExplainerStep {
        explainer.clearUnanswered()
    }

    func allowFolderAccess() -> FolderExplainerRecord? {
        guard let record = explainer.allow() else { return nil }
        save()
        return record
    }

    func declineFolderAccess() -> FolderExplainerRecord? {
        guard let record = explainer.notNow() else { return nil }
        save()
        republishFolderLine()
        return record
    }

    /// The deliberate read is about to start. The Settings button waits until it finishes.
    func noteFolderReadStarted() {
        folderAccessBusy = true
    }

    func noteFolderGranted(_ place: WallpaperPathPlace) {
        let before = explainer.granted
        explainer.noteGranted(place)
        if explainer.granted != before {
            save()
        }
        folderAccessBusy = false
        republishFolderLine()
    }

    func noteFolderDenied(_ place: WallpaperPathPlace) {
        let beforeGranted = explainer.granted
        let beforeDenied = explainer.denied
        explainer.noteDenied(place)
        if explainer.granted != beforeGranted || explainer.denied != beforeDenied {
            save()
        }
        folderAccessBusy = false
        republishFolderLine()
    }

    /// Classifies the current wallpaper for the Settings line. This does not open the file.
    func noteFolderSubject(place: WallpaperPathPlace?, volumeKind: FolderVolumeKind) {
        folderAccessPlace = place
        folderAccessVolumeKind = volumeKind
        folderAccessReady = true
        // A read is in flight. Leave the line as it is until that read finishes.
        guard !folderAccessBusy else { return }
        guard let place else {
            folderAccessStatus = .notNeeded
            return
        }
        folderAccessStatus = FolderAccessStatus.make(
            place: place,
            volumeKind: volumeKind,
            asked: explainer.asked.contains(place),
            granted: explainer.granted.contains(place),
            denied: explainer.denied.contains(place),
            lastRead: folderLastRead(for: place)
        )
    }

    /// Not asked shows the existing explainer. The file is still not opened here.
    func requestFolderAllow() {
        guard folderAccessReady, folderAccessStatus == .notAsked, !folderAccessBusy else { return }
        delegate?.gridBackOfferFolderExplainer()
    }

    /// Not now forgets the ask and shows the explainer again. The write is the usual atomic save.
    func requestFolderAskAgain() {
        guard folderAccessReady, !folderAccessBusy, let place = folderAccessPlace else { return }
        let current = FolderAccessLists(
            asked: explainer.askedList,
            granted: explainer.grantedList,
            denied: explainer.deniedList
        )
        let updated = FolderAccessEdits.askAgain(
            place: place,
            volumeKind: folderAccessVolumeKind,
            asked: current.asked,
            granted: current.granted,
            denied: current.denied,
            lastRead: folderLastRead(for: place)
        )
        guard updated != current else { return }
        explainer.replaceLists(asked: updated.asked, granted: updated.granted, denied: updated.denied)
        save()
        republishFolderLine()
        delegate?.gridBackOfferFolderExplainer()
    }

    func openFolderPrivacySettings() {
        delegate?.gridBackOpenPrivacySettings()
    }

    /// Applies a quiet re-check. The path is only the cache key and is not stored on the line.
    func applyFolderRecheck(
        succeeded: Bool,
        place: WallpaperPathPlace,
        path: String,
        denial: FolderDenialCache
    ) -> FolderDenialCache {
        let current = FolderAccessLists(
            asked: explainer.askedList,
            granted: explainer.grantedList,
            denied: explainer.deniedList
        )
        let result = FolderAccessEdits.recheck(
            succeeded: succeeded,
            place: place,
            path: path,
            modified: nil,
            asked: current.asked,
            granted: current.granted,
            denied: current.denied,
            denial: denial
        )
        if result.lists != current {
            explainer.replaceLists(
                asked: result.lists.asked,
                granted: result.lists.granted,
                denied: result.lists.denied
            )
            save()
            republishFolderLine()
        }
        return result.denial
    }

    private func folderLastRead(for place: WallpaperPathPlace) -> FolderReadResult {
        if explainer.denied.contains(place) { return .denied }
        if explainer.granted.contains(place) { return .granted }
        return .unknown
    }

    private func republishFolderLine() {
        guard folderAccessReady else { return }
        noteFolderSubject(place: folderAccessPlace, volumeKind: folderAccessVolumeKind)
    }

    /// The overlay calls this in the same turn it shows the backdrop. Nothing else writes the ink.
    func setInk(_ ink: Ink, picture: Bool) {
        guard ink != self.ink || picture != backdropIsPicture else { return }
        self.ink = ink
        backdropIsPicture = picture
    }

    func setFolderDropHaptic(_ enabled: Bool) {
        guard enabled != folderDropHaptic else { return }
        folderDropHaptic = enabled
        save()
    }

    func setHotCorner(_ corner: HotCorner) {
        guard corner != hotCorner else { return }
        hotCorner = corner
        corner.save()
        refreshHotCornerConflict()
        hotCornerMonitor.apply(corner: hotCorner) { [weak self] in
            self?.hotCornerTriggered()
        }
    }

    func stopHotCornerMonitor() {
        hotCornerMonitor.tearDown()
    }

    func setTrackpadPinchEnabled(_ enabled: Bool) {
        guard enabled != trackpadPinchEnabled else { return }
        trackpadPinchEnabled = enabled
        TrackpadPinchSetting.save(enabled)
        applyTrackpadPinchMonitor()
    }

    func stopTrackpadPinchMonitor() {
        trackpadPinchMonitor.tearDown()
    }

    private func applyTrackpadPinchMonitor() {
        trackpadPinchMonitor.apply(
            enabled: trackpadPinchEnabled,
            gridIsOpen: isOverlayVisible
        ) { [weak self] trigger in
            self?.trackpadPinchTriggered(trigger)
        }
    }

    /// Re-reads the Dock corner assignment. Read-only, and only for the Settings note.
    func refreshHotCornerConflict() {
        let dock = DockHotCornerReader.values(for: hotCorner)
        hotCornerConflictNote = DockHotCornerConflict.note(
            chosen: hotCorner,
            action: dock.action,
            modifier: dock.modifier
        )
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        launchedAt = Date()
        observeVoiceOver()
        register(shortcut)
        refreshHotCornerConflict()
        hotCornerMonitor.apply(corner: hotCorner) { [weak self] in
            self?.hotCornerTriggered()
        }
        applyTrackpadPinchMonitor()
        // A brand-new install may still show the Launchpad question inside the first
        // scan. The tip waits for that answer. An update has no question, so the tip
        // is scheduled from here.
        if persistEnabled && !hadStateFile {
            awaitingImportDecision = true
        } else {
            scheduleFirstRunHint(importAlertShown: false)
        }
        watcher.start(paths: catalog.roots().map(\.path)) { [weak self] in
            self?.rescan()
        }
        rescan()
    }

    func toggleOverlay() {
        if isOverlayVisible {
            hideOverlay()
        } else {
            showOverlay()
        }
    }

    func showOverlay() {
        clearDismissedOverlay()
        isOverlayVisible = true
        trackpadPinchMonitor.noteGridIsOpen(true)
        delegate?.gridBackShowOverlay()
        rescan()
    }

    func hideOverlay() {
        guard isOverlayVisible else { return }
        isOverlayVisible = false
        trackpadPinchMonitor.noteGridIsOpen(false)
        delegate?.gridBackHideOverlay()
    }

    /// The overlay reports each step of the fade. Search and the open folder stay
    /// until the close has finished, so the fade-out matches what was on screen.
    /// The next open clears them first if that close was reversed.
    func consumeCloseStyle() -> GridFade.CloseStyle {
        let style = closeStyle
        closeStyle = .mirror
        return style
    }

    func setFadePhase(_ phase: GridFade.Phase, closeStyle: GridFade.CloseStyle = .mirror) {
        if phase == .closing {
            self.closeStyle = closeStyle
        } else {
            self.closeStyle = .mirror
        }
        fadePhase = phase
        if phase == .closed {
            clearDismissedOverlay()
        }
    }

    private func clearDismissedOverlay() {
        searchQuery = ""
        selectedResultIndex = 0
        launchError = nil
        closeFolder()
    }

    func showSettings() {
        delegate?.gridBackShowSettings(sectionID: nil)
    }

    /// Opens Settings on the How to use section, including when the window is already open.
    func showHowTo() {
        delegate?.gridBackShowSettings(sectionID: HowToUseGridBack.sectionID)
    }

    func setSearchQuery(_ text: String) {
        let cleaned = SearchQueryText.cleaned(text)
        guard cleaned != searchQuery else { return }
        searchQuery = cleaned
        selectedResultIndex = 0
        launchError = nil
        if !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            requestCloseFolder()
        }
    }

    /// Command-Q while a GridBack window is key. The first press shows a note.
    /// A second press inside the confirmation window quits. Returns true when
    /// the key event should be swallowed.
    func takeQuitChord(
        characters: String,
        modifiers: KeyModifiers,
        at time: TimeInterval,
        windowIsKey: Bool,
        isRepeat: Bool
    ) -> Bool {
        switch quitConfirmation.decide(
            characters: characters,
            modifiers: modifiers,
            at: time,
            windowIsKey: windowIsKey,
            isRepeat: isRepeat
        ) {
        case .pass:
            return false
        case .swallow:
            return true
        case .arm:
            showQuitNote()
            return true
        case .quit:
            quitNoteTicket += 1
            quitNote = nil
            NSApp.terminate(nil)
            return true
        }
    }

    func setPressedID(_ id: String?) {
        pressedID = id
    }

    func selectPage(_ page: Int) {
        guard layout.pages.indices.contains(page) else { return }
        currentPage = page
    }

    private var escapeGate = DragEscapeGate()

    func notePointerReleased() {
        escapeGate.pointerReleased()
    }

    func handleKeyDown(keyCode: UInt16, characters: String, modifiers: KeyModifiers) -> Bool {
        guard isOverlayVisible else { return false }
        switch escapeGate.handle(
            keyCode: keyCode,
            modifiers: modifiers,
            dragIsActive: heldDrag.isActive,
            folderIsOpen: openFolderID != nil,
            isSearching: isSearching,
            pointerIsDown: NSEvent.pressedMouseButtons != 0
        ) {
        case .cancelDrag:
            var drag = heldDrag
            _ = drag.escape()
            heldDrag = drag
            return true
        case .ignore:
            return true
        case .clearSearch:
            return apply(.clearSearch)
        case .closeFolder:
            return apply(.closeFolder)
        case .dismissGrid:
            return apply(.dismiss)
        case .pass:
            break
        }
        var drag = heldDrag
        let command = OverlayCommanding.command(
            keyCode: keyCode,
            characters: characters,
            modifiers: modifiers,
            isSearching: isSearching,
            folderIsOpen: openFolderID != nil,
            columns: layout.metrics.columns,
            drag: &drag
        )
        heldDrag = drag
        switch command {
        case .cancelDrag:
            return true
        case .key(let action):
            return apply(action)
        }
    }

    func beginHeldGridDrag(appID: String) {
        var drag = heldDrag
        drag.beginGrid(appID: appID, origin: layout)
        heldDrag = drag
    }

    func beginHeldFolderDrag(appID: String, folderID: String, index: Int) {
        var drag = heldDrag
        drag.pickInsideFolder(appID: appID, folderID: folderID, index: index, origin: layout)
        heldDrag = drag
    }

    func updateHeldFolderIndex(_ index: Int) {
        var drag = heldDrag
        drag.updateFolderIndex(index)
        heldDrag = drag
    }

    func noteHeldExtracted() {
        var drag = heldDrag
        drag.markExtracted()
        heldDrag = drag
    }

    func beginHeldInsertion(folderID: String, index: Int) {
        var drag = heldDrag
        drag.beginInsertion(folderID: folderID, index: index)
        heldDrag = drag
    }

    func updateHeldInsertion(index: Int) {
        var drag = heldDrag
        drag.updateInsertion(index: index)
        heldDrag = drag
    }

    func leaveHeldInsertion() {
        var drag = heldDrag
        drag.leaveInsertion()
        heldDrag = drag
    }

    func resolveHoverRelease(insideContent: Bool) -> HeldDrag.Outcome {
        var drag = heldDrag
        let outcome = drag.resolveHoverRelease(insideContent: insideContent)
        heldDrag = drag
        return outcome
    }

    func completeHeldDrag() -> HeldDrag.Outcome {
        var drag = heldDrag
        let outcome = drag.complete()
        heldDrag = drag
        return outcome
    }

    private func apply(_ action: SearchKeyAction) -> Bool {
        switch action {
        case .startOrAppend(let text):
            let updated = SearchQueryText.cleaned(searchQuery + text)
            if updated != searchQuery {
                searchQuery = updated
                selectedResultIndex = 0
                launchError = nil
            }
        case .backspace:
            if !searchQuery.isEmpty {
                searchQuery.removeLast()
            }
            selectedResultIndex = 0
        case .clearSearch:
            searchQuery = ""
            selectedResultIndex = 0
        case .dismiss:
            hideOverlay()
        case .closeFolder:
            if folderCloseInFlight {
                closeFolder()
                hideOverlay()
            } else {
                requestCloseFolder()
            }
        case .launchSelected:
            guard let id = SearchLaunch.id(
                keyCode: SearchKeyRouting.returnKeyCode,
                characters: "\r",
                modifiers: [],
                isSearching: true,
                columns: layout.metrics.columns,
                resultIDs: searchResults.map(\.id),
                selectedIndex: selectedResultIndex
            ) else { return true }
            launch(id: id)
        case .moveSelection(let delta):
            let count = searchResults.count
            guard count > 0 else { return true }
            selectedResultIndex = min(max(0, selectedResultIndex + delta), count - 1)
        case .changePage(let delta):
            guard !layout.pages.isEmpty else { return true }
            currentPage = min(max(0, currentPage + delta), layout.pages.count - 1)
        case .ignored:
            return false
        }
        return true
    }

    func launch(id: String) {
        guard let record = appsByID[id] else {
            showLaunchError(String(localized: "That app is no longer available."))
            return
        }
        closeStyle = .launch
        launcher.launch(record) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .failure(let error):
                    if self.fadePhase != .closing {
                        self.closeStyle = .mirror
                    }
                    self.log.error("Launch failed for \(record.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    self.showLaunchError(String(localized: "Couldn't open \(record.displayName)."))
                case .success(let launched):
                    if let launched {
                        // Hand the foreground to the app we just opened.
                        // macOS 14+ calls this yieldActivation(to:), then
                        // activate(from:options:) on the launched app.
                        NSApp.yieldActivation(to: launched)
                        _ = launched.activate(from: .current, options: [])
                    }
                    self.hideOverlay()
                }
            }
        }
    }

    func openFolder(_ id: String) {
        guard layout.folder(id) != nil else { return }
        openFolderID = id
    }

    /// Asks the open folder to play its close. The folder view removes itself when that finishes.
    func requestCloseFolder() {
        guard openFolderID != nil else { return }
        guard !folderCloseInFlight else { return }
        folderCloseInFlight = true
        folderCloseRequest += 1
    }

    func closeFolder() {
        openFolderID = nil
        folderCloseInFlight = false
    }

    func group(draggedAppID: String, targetID: String) {
        let previous = layout
        let updated = FolderEditing.group(layout: previous, draggedAppID: draggedAppID, targetID: targetID)
        guard updated != previous else { return }
        layout = updated
        if let created = FolderEditing.createdFolderID(before: previous, after: updated) {
            openFolderID = created
        }
        if let path = updated.indexPath(of: targetID) ?? updated.folders.compactMap({ folder in
            folder.appIDs.contains(draggedAppID) ? updated.indexPath(of: folder.id) : nil
        }).first {
            currentPage = path.page
        }
        save()
    }

    func commitFolderInsert(appID: String, folderID: String, index: Int) {
        let updated = FolderEditing.insertApp(layout: layout, appID: appID, folderID: folderID, at: index)
        guard updated != layout else { return }
        layout = updated
        openFolderID = folderID
        save()
    }

    func commitFolderReorder(appID: String, folderID: String, index: Int) {
        let updated = FolderEditing.moveWithinFolder(layout: layout, appID: appID, folderID: folderID, to: index)
        guard updated != layout else { return }
        layout = updated
        save()
    }

    func renameFolder(_ id: String, to name: String) {
        let updated = FolderEditing.rename(layout: layout, folderID: id, name: name)
        guard updated != layout else { return }
        layout = updated
        save()
    }

    func commitReorder(_ layout: Layout, page: Int, focusAppID: String? = nil) {
        guard !isSearching else { return }
        if layout != self.layout {
            self.layout = layout
            save()
        }
        // A missing folder must not stay open. Escape would otherwise close
        // that folder instead of the grid.
        if let openFolderID, self.layout.folder(openFolderID) == nil {
            closeFolder()
        }
        if let focusAppID {
            voiceOverFocusToken += 1
            voiceOverAppID = focusAppID
        }
        selectPage(page)
    }

    func beginShortcutRecording() {
        isRecordingShortcut = true
        shortcutStatus = String(localized: "Press a shortcut. Escape cancels.")
    }

    func cancelShortcutRecording() {
        isRecordingShortcut = false
        shortcutStatus = nil
    }

    func tryAdoptShortcut(_ chord: ShortcutChord) {
        let previous = shortcut
        let status = hotkey.register(chord) { [weak self] in
            self?.hotkeyPressed()
        }
        guard !ShortcutNotices.registrationFailed(status) else {
            shortcutStatus = ShortcutNotices.registrationFailure(
                shortcut: chord.displayString,
                status: status
            )
            // The new combination was refused. Put the previous one back and
            // keep whatever status that second call actually returned.
            let restored = hotkey.register(previous) { [weak self] in
                self?.hotkeyPressed()
            }
            hotkeyRegistrationStatus = restored
            return
        }
        shortcut = chord
        hotkeyRegistrationStatus = status
        shortcutStatus = nil
        isRecordingShortcut = false
        save()
    }

    func resetShortcutToDefault() {
        tryAdoptShortcut(.default)
    }

    func noteShortcutRejection(_ rejection: ShortcutRejection) {
        switch rejection {
        case .needsModifier:
            shortcutStatus = String(localized: "Include Control, Option, or Command.")
        case .modifierKeyOnly:
            shortcutStatus = String(localized: "Press a letter, number, or function key together with Control, Option, or Command.")
        }
    }

    private func rescan() {
        if scanInFlight {
            scanQueued = true
            return
        }
        scanInFlight = true
        isScanning = appsByID.isEmpty
        let catalog = self.catalog
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let records = catalog.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply(records)
                self.scanInFlight = false
                if self.scanQueued {
                    self.scanQueued = false
                    self.rescan()
                }
            }
        }
    }

    private func apply(_ records: [AppRecord]) {
        isScanning = false
        if records.isEmpty && !appsByID.isEmpty {
            persistenceWarning = String(localized: "Couldn't refresh the app list. Showing the last layout.")
            return
        }
        // Keep an app that this scan missed when its bundle is still on disk,
        // so a partial read of an Applications folder does not delete the layout.
        var discovered = records
        var seen = Set(discovered.map(\.id))
        for id in layout.orderedIDs where !seen.contains(id) {
            guard let previous = appsByID[id],
                  FileManager.default.fileExists(atPath: previous.bundlePath) else {
                continue
            }
            discovered.append(previous)
            seen.insert(id)
        }
        let byID = Dictionary(discovered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The first layout is chosen here, before it is saved. A true first launch
        // can offer the old Launchpad layout. A state.json that already exists cannot.
        let choice = firstLayoutChoice(discovered: discovered)
        let updated: Layout
        switch choice {
        case .saved:
            updated = LayoutEditor.merge(existing: layout, discovered: discovered)
        case .fresh:
            updated = LayoutEditor.freshLayout(apps: discovered, metrics: layout.metrics.clamped)
            hasSavedLayout = true
        case .imported(let plan):
            updated = LayoutEditor.merge(existing: plan.layout, discovered: discovered)
            hasSavedLayout = true
            launchpadImportAsked = true
        case .freshAfterChoice:
            updated = LayoutEditor.freshLayout(apps: discovered, metrics: layout.metrics.clamped)
            hasSavedLayout = true
            launchpadImportAsked = true
        }
        appsByID = byID
        let changed = updated != layout
        if changed {
            layout = updated
            clampPage()
        }
        if changed || choice.savesEvenWhenUnchanged {
            save()
        }
        refreshIcons(discovered)
        if selectedResultIndex >= searchResults.count {
            selectedResultIndex = 0
        }
        guard awaitingImportDecision else { return }
        awaitingImportDecision = false
        let showedAlert = choice.showedImportAlert
        // Leave apply() before the tip is presented. The alert, when there was one,
        // has already closed. One delay, not a repeating timer.
        DispatchQueue.main.async { [weak self] in
            self?.scheduleFirstRunHint(importAlertShown: showedAlert)
        }
    }

    private enum FirstLayoutChoice {
        case saved
        case fresh
        case imported(LaunchpadImportPlan)
        case freshAfterChoice

        var savesEvenWhenUnchanged: Bool {
            switch self {
            case .imported, .freshAfterChoice:
                return true
            case .saved, .fresh:
                return false
            }
        }

        var showedImportAlert: Bool {
            switch self {
            case .imported, .freshAfterChoice:
                return true
            case .saved, .fresh:
                return false
            }
        }
    }

    /// Offers the old layout only when this launch had no `state.json` and at least one app maps.
    private func firstLayoutChoice(discovered: [AppRecord]) -> FirstLayoutChoice {
        guard !hasSavedLayout else { return .saved }
        guard persistEnabled, !hadStateFile else { return .fresh }
        let stateFileExists = FileManager.default.fileExists(atPath: store.stateURL.path)
        guard let databaseURL = LaunchpadDatabaseLocation.defaultDatabaseURL(),
              let plan = LaunchpadImport.plan(
                at: databaseURL,
                installed: discovered,
                metrics: layout.metrics.clamped
              ),
              LaunchpadImportPrompt.shouldOffer(stateFileExists: stateFileExists, appsImported: plan.appsImported)
        else {
            return .fresh
        }
        let alert = launchpadAlert(
            message: LaunchpadImportPrompt.firstRunTitle,
            informative: LaunchpadImportPrompt.firstRunDetail(
                pages: plan.pages,
                folders: plan.folders,
                apps: plan.appsImported
            ),
            confirm: String(localized: "Import"),
            alternate: String(localized: "Start fresh")
        )
        if present(alert) == .alertFirstButtonReturn {
            return .imported(plan)
        }
        return .freshAfterChoice
    }

    func refreshLaunchpadImportAvailability() {
        let installed = Array(appsByID.values)
        launchpadImportAvailability = LaunchpadImport.availability(
            at: LaunchpadDatabaseLocation.defaultDatabaseURL(),
            installed: installed,
            metrics: layout.metrics.clamped
        )
    }

    /// Confirms, backs up `state.json`, then replaces the layout with the old Launchpad layout.
    func importOldLaunchpadLayout() {
        guard persistEnabled else { return }
        let installed = Array(appsByID.values)
        let metrics = layout.metrics.clamped
        guard let databaseURL = LaunchpadDatabaseLocation.defaultDatabaseURL(),
              let plan = LaunchpadImport.plan(at: databaseURL, installed: installed, metrics: metrics),
              plan.appsImported > 0 else {
            launchpadImportAvailability = LaunchpadImport.availability(
                at: LaunchpadDatabaseLocation.defaultDatabaseURL(),
                installed: installed,
                metrics: metrics
            )
            return
        }
        launchpadImportAvailability = .ready
        let alert = launchpadAlert(
            message: LaunchpadImportPrompt.settingsTitle,
            informative: LaunchpadImportPrompt.settingsDetail(
                pages: plan.pages,
                folders: plan.folders,
                apps: plan.appsImported
            ),
            confirm: String(localized: "Import"),
            alternate: String(localized: "Cancel")
        )
        guard present(alert) == .alertFirstButtonReturn else { return }
        do {
            _ = try store.backupStateFile()
        } catch {
            persistenceWarning = String(localized: "Couldn't save a backup of the current layout.")
            return
        }
        launchpadImportAsked = true
        let merged = LayoutEditor.merge(existing: plan.layout, discovered: installed)
        closeFolder()
        if heldDrag.isActive {
            heldDrag = HeldDrag()
        }
        layout = merged
        currentPage = 0
        clampPage()
        save()
    }

    /// Writes the current layout to a file the person chooses. Nothing is uploaded.
    func exportLayout() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export layout")
        panel.prompt = String(localized: "Export")
        panel.message = String(localized: "Save a copy of your layout on this Mac.")
        panel.nameFieldStringValue = LayoutFile.suggestedFilename
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [.json]
        panel.allowsOtherFileTypes = false
        guard present(panel) == .OK, let url = panel.url else { return }

        let document = LayoutFile.capture(layout: layout, apps: Array(appsByID.values))
        do {
            let data = try LayoutFile.encode(document)
            try withChosenFile(url) { destination in
                try data.write(to: destination, options: .atomic)
            }
        } catch {
            log.error("Layout export failed")
            presentLayoutNotice(
                message: String(localized: "Couldn't save the layout file."),
                informative: String(localized: "Try another folder.")
            )
        }
    }

    /// Replaces the layout with a file the person chooses. Installed apps that
    /// are not in the file stay in the grid. A file that is not a GridBack layout
    /// is left unused, and the current layout stays as it is.
    func restoreLayout() {
        guard persistEnabled else {
            presentLayoutNotice(
                message: String(localized: "Couldn't save the layout on this Mac."),
                informative: nil
            )
            return
        }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Restore layout")
        panel.prompt = String(localized: "Restore")
        panel.message = String(localized: "Choose a GridBack layout file.")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.allowsOtherFileTypes = true
        guard present(panel) == .OK, let url = panel.url else { return }

        let data: Data
        do {
            data = try withChosenFile(url) { try Data(contentsOf: $0) }
        } catch {
            presentLayoutError(.unreadable)
            return
        }

        let result: LayoutRestoreResult
        do {
            result = try LayoutFile.restore(
                data,
                installed: Array(appsByID.values),
                metrics: layout.metrics
            )
        } catch let error as LayoutFileError {
            presentLayoutError(error)
            return
        } catch {
            presentLayoutError(.unreadable)
            return
        }

        closeFolder()
        if heldDrag.isActive {
            heldDrag = HeldDrag()
        }
        searchQuery = ""
        selectedResultIndex = 0
        layout = result.layout
        currentPage = 0
        clampPage()
        if save() {
            presentLayoutNotice(message: result.title, informative: result.detail)
        } else {
            presentLayoutNotice(
                message: String(localized: "Couldn't save the layout on this Mac."),
                informative: result.detail
            )
        }
    }

    private func launchpadAlert(message: String, informative: String?, confirm: String, alternate: String) -> NSAlert {
        noticeAlert(message: message, informative: informative, confirm: confirm, alternate: alternate)
    }

    private func noticeAlert(message: String, informative: String?, confirm: String, alternate: String?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = message
        if let informative {
            alert.informativeText = informative
        }
        alert.alertStyle = .informational
        alert.icon = NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName)
        alert.addButton(withTitle: confirm)
        if let alternate {
            alert.addButton(withTitle: alternate)
            alert.buttons[1].keyEquivalent = "\u{1b}"
        }
        alert.window.level = .floating
        return alert
    }

    private func presentLayoutNotice(message: String, informative: String?) {
        _ = present(noticeAlert(
            message: message,
            informative: informative,
            confirm: String(localized: "OK"),
            alternate: nil
        ))
    }

    private func presentLayoutError(_ error: LayoutFileError) {
        presentLayoutNotice(message: error.title, informative: error.detail)
    }

    private func withChosenFile<T>(_ url: URL, _ work: (URL) throws -> T) throws -> T {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try work(url)
    }

    /// Shows the alert on the Space the user is currently on.
    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        alert.window.collectionBehavior.insert(.moveToActiveSpace)
        return alert.runModal()
    }

    /// Shows a save or open panel in front. An accessory app is sometimes left behind.
    private func present(_ panel: NSSavePanel) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal()
    }

    private func refreshIcons(_ records: [AppRecord]) {
        var next: [String: NSImage] = [:]
        next.reserveCapacity(records.count)
        for record in records {
            if let existing = iconImages[record.id] {
                next[record.id] = existing
                continue
            }
            let icon = NSWorkspace.shared.icon(forFile: record.bundlePath)
            icon.size = NSSize(width: 256, height: 256)
            next[record.id] = icon
        }
        iconImages = next
    }

    private func observeVoiceOver() {
        voiceOverObservation = NSWorkspace.shared.observe(
            \.isVoiceOverEnabled,
            options: [.initial, .new]
        ) { [weak self] workspace, _ in
            let enabled = workspace.isVoiceOverEnabled
            if Thread.isMainThread {
                self?.voiceOverEnabled = enabled
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.voiceOverEnabled = enabled
                }
            }
        }
    }

    private func hotkeyPressed() {
        delegate?.gridBackHotkeyPressed()
        toggleOverlay()
    }

    /// Same open and close path as the keyboard shortcut.
    private func hotCornerTriggered() {
        if FolderPromptHotkey.action(systemPromptWaiting: FolderAccessRead.isWaitingForSystemPrompt) == .drop {
            return
        }
        hotkeyPressed()
    }

    /// Pinch-in opens a closed grid. Pinch-out closes an open grid. Same path as the shortcut.
    private func trackpadPinchTriggered(_ trigger: TrackpadPinchTrigger) {
        if FolderPromptHotkey.action(systemPromptWaiting: FolderAccessRead.isWaitingForSystemPrompt) == .drop {
            return
        }
        switch trigger {
        case .open:
            guard !isOverlayVisible else { return }
        case .close:
            guard isOverlayVisible else { return }
        }
        hotkeyPressed()
    }

    private func register(_ chord: ShortcutChord) {
        let status = hotkey.register(chord) { [weak self] in
            self?.hotkeyPressed()
        }
        hotkeyRegistrationStatus = status
        if ShortcutNotices.registrationFailed(status) {
            log.error("Hotkey registration failed: \(Int(status), privacy: .public)")
        }
    }

    /// Writes the flag when the person closes the tip. Quitting before that leaves it unset.
    func markFirstRunHintShown() {
        guard firstRunHintShown != true else { return }
        firstRunHintShown = true
        save()
    }

    private func scheduleFirstRunHint(importAlertShown: Bool) {
        guard !hintScheduleArmed else { return }
        #if DEBUG
        let force = FirstRunHintDebug.isEnabled(arguments: ProcessInfo.processInfo.arguments)
        #else
        let force = false
        #endif
        let history = FirstRunHint.history(hadStateFileAtLaunch: hadStateFile, savedFlag: firstRunHintShown)
        guard FirstRunHint.shouldPresent(history: history, force: force) else { return }
        hintScheduleArmed = true
        let delay = FirstRunHint.presentationDelay(
            importAlertShown: importAlertShown,
            secondsSinceLaunch: Date().timeIntervalSince(launchedAt)
        )
        log.info("First-run hint scheduled delay=\(delay, privacy: .public) afterImportAlert=\(importAlertShown, privacy: .public)")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.delegate?.gridBackOfferFirstRunHint()
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard persistEnabled else { return false }
        let state = PersistedState(
            layout: layout,
            shortcut: shortcut,
            askedLocations: explainer.askedList,
            grantedLocations: explainer.grantedList,
            deniedLocations: explainer.deniedList,
            folderDropHaptic: folderDropHaptic,
            launchpadImportAsked: launchpadImportAsked,
            firstRunHintShown: firstRunHintShown
        )
        do {
            try store.save(state)
            return true
        } catch {
            persistenceWarning = String(localized: "Couldn't save the layout on this Mac.")
            log.error("Save failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func clampPage() {
        if layout.pages.isEmpty {
            currentPage = 0
        } else if currentPage >= layout.pages.count {
            currentPage = layout.pages.count - 1
        }
    }

    private func showQuitNote() {
        quitNoteTicket += 1
        let ticket = quitNoteTicket
        quitNoteID += 1
        let note = String(localized: "Press ⌘Q again to quit GridBack")
        quitNote = note
        announceQuit(note)
        DispatchQueue.main.asyncAfter(deadline: .now() + QuitConfirmation.window) { [weak self] in
            guard let self, self.quitNoteTicket == ticket else { return }
            self.quitNote = nil
        }
    }

    private func announceQuit(_ note: String) {
        let element: Any = NSApp.keyWindow ?? NSApp!
        NSAccessibility.post(
            element: element,
            notification: .announcementRequested,
            userInfo: [
                .announcement: note,
                .priority: NSNumber(value: NSAccessibilityPriorityLevel.high.rawValue)
            ]
        )
    }

    private func showLaunchError(_ message: String) {
        launchErrorTicket += 1
        let ticket = launchErrorTicket
        launchError = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.launchErrorTicket == ticket else { return }
            self.launchError = nil
        }
    }

    private static func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let standard = base.appendingPathComponent("GridBack", isDirectory: true)
        // Debug tests point state.json at a temporary folder. Release builds never read that variable.
        #if DEBUG
        return StateDirectory.resolve(
            standard: standard,
            environment: ProcessInfo.processInfo.environment,
            allowsOverride: true
        )
        #else
        return standard
        #endif
    }

    private enum InitialLoad {
        case loaded(PersistedState)
        case missing
        case failed(String, allowSave: Bool)
    }

    private static func loadInitial(from store: PersistenceStore) -> InitialLoad {
        do {
            if let state = try store.load() {
                return .loaded(state)
            }
            return .missing
        } catch {
            do {
                _ = try store.quarantineStateFile()
                return .failed(
                    String(localized: "The saved layout couldn't be read. GridBack moved that file aside and started a new layout."),
                    allowSave: true
                )
            } catch {
                return .failed(
                    String(localized: "The saved layout couldn't be read. GridBack left the file in place and is using a temporary layout."),
                    allowSave: false
                )
            }
        }
    }
}
