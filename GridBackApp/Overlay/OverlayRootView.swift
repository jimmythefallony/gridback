import AppKit
import GridBackCore
import SwiftUI

struct OverlayRootView: View {
    @ObservedObject var model: GridBackModel
    @State private var reorder: GridReorderSession?
    @State private var finger: CGPoint = .zero
    @State private var blockLaunch = false
    @State private var visualPage: CGFloat = 0
    @State private var isSwiping = false
    @State private var fingerDown = false
    @State private var swipeOrigin: Double = 0
    @State private var settleGeneration = 0
    @State private var settleTarget: Int?
    @State private var swipe = PageDragTracker()
    @State private var armedTarget: String?
    @State private var dropTarget: String?
    @State private var dropPhase: FolderDropPhase?
    @State private var folderMake = FolderMakeWatch()
    @State private var dragLayout: LaunchGridLayout?
    @StateObject private var armClock = ArmClock()
    @StateObject private var pointerHandoff = PointerHandoff()
    @State private var folderDragID: String?
    @State private var folderHandoff = false
    @State private var dragSettled = false
    @State private var folderPanel = CGRect.zero
    @State private var folderIconFrames: [String: CGRect] = [:]
    @State private var gridChromeVisible = true
    @State private var holdOpen = FolderHoldOpen.Watch()
    @State private var insertingIntoFolder: String?
    @State private var folderClickGate = FolderClickGate()
    @State private var returningHome = false
    @State private var insertIndex = 0
    @State private var insertionAnchor = CGRect.null
    @State private var showingInsertionGap = false
    @State private var holdOpenSuspended = false
    @State private var holdDismiss = false
    @State private var folderClosePulse = 0
    @State private var dropScale: CGFloat = 1
    @State private var dropOpacity: Double = 1
    @State private var absorbingIntoFolder = false
    @State private var pendingClosedDrop: PendingClosedDrop?
    @State private var closedDropToken = 0
    @State private var iconPageScale: CGFloat = CGFloat(GridFade.iconScale)
    @State private var iconPageOpacity: Double = 0
    @State private var appliedIconPhase: GridFade.Phase = .closed
    @State private var overlayDismissalPending = false
    @State private var iconMotion = 0
    @State private var iconPress = IconPress()
    @State private var dragHome = CGPoint.zero
    @State private var slideToken = 0
    @State private var dragReturn: DragReturn?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var iconDragActive: Bool {
        reorder != nil || folderDragID != nil
    }

    var body: some View {
        GeometryReader { overlay in
            let metrics = model.layout.metrics.clamped
            let chrome = LaunchGridLayout.make(
                overlayWidth: overlay.size.width,
                overlayHeight: overlay.size.height,
                columns: metrics.columns,
                rows: metrics.rows,
                reserve: model.screenReserve
            )
            let pages = reorder?.preview.pages ?? model.layout.pages
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if model.openFolderID == nil && reorder == nil && folderDragID == nil {
                            model.hideOverlay()
                        }
                    }

                Group {
                    if model.isScanning && model.appsByID.isEmpty {
                        Text(String(localized: "Looking for apps…"))
                            .font(.title3)
                            .foregroundStyle(model.ink.label.color)
                    } else if pages.isEmpty && !model.isSearching {
                        Text(String(localized: "No apps found in Applications, System Applications, or your home Applications folder."))
                            .font(.title3)
                            .foregroundStyle(model.ink.label.color)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    } else if model.isSearching {
                        SearchResultsView(model: model, layout: chrome)
                            .padding(.top, chrome.topChrome)
                            .padding(.bottom, chrome.bottomChrome)
                            .padding(.leading, chrome.originX)
                            .padding(.trailing, max(0, chrome.pageWidth - chrome.originX - chrome.gridWidth))
                    } else {
                        // The wallpaper is an AppKit image, so it does not zoom.
                        // The page is not flattened into one layer: closed
                        // folder glass has to sample the wallpaper behind it.
                        pageStrip(pages: pages, layout: chrome)
                            .frame(width: chrome.pageWidth, height: chrome.gridHeight)
                            .scaleEffect(iconPageScale, anchor: .center)
                            .opacity(iconPageOpacity)
                            .position(
                                x: overlay.size.width / 2,
                                y: chrome.originY + chrome.gridHeight / 2
                            )
                    }
                }
                .opacity(gridChromeVisible ? 1 : 0)

                SearchPill(query: searchQueryBinding)
                    .position(x: chrome.contentCenterX, y: chrome.searchCenterY)
                    .opacity(gridChromeVisible ? 1 : 0)

                if !model.isSearching && !pages.isEmpty {
                    PageControls(
                        pageCount: pages.count,
                        position: visualPage,
                        selectedPage: displayedPage
                    ) { page in
                        turnToPage(page, pageWidth: chrome.pageWidth)
                    }
                    .position(x: chrome.contentCenterX, y: chrome.pageControlCenterY)
                    .opacity(gridChromeVisible ? 1 : 0)
                }

                if let folderID = model.openFolderID, let folder = model.layout.folder(folderID) {
                    FolderCover(
                        model: model,
                        folder: folder,
                        arrangedIDs: arrangedFolderIDs(folder),
                        layout: chrome,
                        tileCenter: folderTileCenter(folderID, layout: chrome, overlaySize: overlay.size),
                        restCenterX: chrome.contentCenterX,
                        reduceMotion: reduceMotion,
                        collapse: folderHandoff,
                        closePulse: folderClosePulse,
                        passesDragThrough: !folderClickGate.outsideClickClosesFolder,
                        suppressLaunch: blockLaunch,
                        returningHome: returningHome,
                        gridChromeVisible: $gridChromeVisible,
                        iconFrames: $folderIconFrames,
                        panelFrame: $folderPanel,
                        hiddenID: folderHeldID
                    )
                }

                if showsFloatingDragTile {
                    draggedTile((reorder?.appID ?? folderDragID) ?? "", iconSide: chrome.iconSide)
                        .id("held-icon")
                        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                        .scaleEffect(dropScale, anchor: .center)
                        .opacity(dropOpacity)
                        .position(finger)
                        .allowsHitTesting(false)
                }

                if let warning = model.persistenceWarning {
                    banner(warning, color: Color.orange.opacity(0.92))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, max(18, model.screenReserve.top + 8))
                }

                if let launchError = model.launchError {
                    banner(launchError, color: Color.red.opacity(0.92))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, max(72, model.screenReserve.bottom + 24))
                }
            }
            .overlay(alignment: .top) {
                if let note = model.quitNote {
                    QuitNote(
                        text: note,
                        foreground: model.ink.label.color,
                        background: model.ink.searchPill.color
                    )
                    .id(model.quitNoteID)
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
                    .padding(.top, chrome.searchCenterY + 26)
                    .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "overlay")
            .overlay {
                IconPressCatcher(
                    hit: { point in
                        self.pressHit(at: point, layout: chrome) != nil
                    },
                    onDown: { point in
                        self.iconDown(point, layout: chrome)
                    },
                    onDrag: { point in
                        self.iconDrag(point, layout: chrome)
                    },
                    onUp: {
                        self.iconUp(layout: chrome, overlaySize: overlay.size)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                ScrollCatcher(isEnabled: reorder == nil && !model.isSearching && model.openFolderID == nil) { event in
                    handleScroll(event, pageWidth: chrome.pageWidth, pageCount: model.layout.pages.count)
                }
            }
            .onAppear {
                self.visualPage = CGFloat(self.model.currentPage)
                self.applyIconPhase(self.model.fadePhase, from: self.appliedIconPhase)
            }
            .onChange(of: iconDragActive) { _, active in
                model.setPointerDragActive(active)
            }
            .onChange(of: armClock.tick) { _, _ in
                guard self.dragReturn?.floating != true, !self.model.heldDrag.suppressCommit else { return }
                guard !absorbingIntoFolder else { return }
                guard reorder != nil, insertingIntoFolder == nil, let dragLayout else { return }
                updateReorder(at: finger, layout: dragLayout)
            }
            .onChange(of: displayedPage) { _, newPage in
                // The swipe commit sets this page itself and animates with the finger's speed.
                if self.isSwiping && self.settleTarget == newPage && !self.fingerDown {
                    return
                }
                self.followPage(newPage, pageWidth: chrome.pageWidth)
            }
            .onChange(of: model.heldDrag.suppressCommit) { _, suppressed in
                if suppressed, let layout = self.dragLayout {
                    self.slideDragHome(layout: layout)
                }
            }
            .onChange(of: model.isOverlayVisible) { _, visible in
                if visible {
                    self.releaseDismissedChromeIfNeeded()
                } else {
                    self.overlayDismissalPending = true
                    if self.model.fadePhase == .closed {
                        self.releaseDismissedChromeIfNeeded()
                    }
                }
            }
            .onChange(of: model.fadePhase) { old, phase in
                self.applyIconPhase(phase, from: old)
                if phase == .closed {
                    self.releaseDismissedChromeIfNeeded()
                }
            }
            .onChange(of: model.folderCloseRequest) { _, _ in
                holdDismiss = true
                folderClosePulse += 1
                let duration = FolderMorph.closeDuration(reduceMotion: reduceMotion)
                let curve: Animation = reduceMotion
                    ? .easeOut(duration: duration)
                    : .easeIn(duration: duration)
                withAnimation(curve) {
                    gridChromeVisible = true
                }
            }
            .onChange(of: model.openFolderID) { _, id in
                if id == nil {
                    gridChromeVisible = true
                    holdOpenSuspended = false
                    holdDismiss = false
                }
            }
        }
        .environment(\.ink, model.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(InterfaceIdentifiers.grid)
    }

    private var displayedPage: Int {
        reorder?.page ?? model.currentPage
    }

    private var searchQueryBinding: Binding<String> {
        Binding(
            get: { model.searchQuery },
            set: { model.setSearchQuery($0) }
        )
    }

    private func pageStrip(pages: [[GridBackCore.GridItem]], layout: LaunchGridLayout) -> some View {
        HStack(spacing: 0) {
            ForEach(pages.indices, id: \.self) { index in
                AppGridView(
                    model: model,
                    layout: layout,
                    items: pages[index],
                    hiddenID: gridHeldID,
                    hiddenFolderID: model.openFolderID,
                    dropTargetID: dropTarget,
                    dropPhase: dropPhase,
                    blockLaunch: blockLaunch,
                    neighborSlide: FolderNeighborSlide.forDrag(
                        reduceMotion: reduceMotion,
                        returningHome: dragReturn?.homeHidden == true && reorder != nil
                    ),
                    displayFolders: (reorder?.preview ?? model.layout).folders,
                    suppressedAppID: model.heldDrag.heldAppID
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .offset(x: -visualPage * layout.pageWidth)
        .frame(width: layout.pageWidth, height: layout.gridHeight, alignment: .leading)
    }

    private func pressHit(at point: CGPoint, layout: LaunchGridLayout) -> IconHit? {
        let page = min(self.model.currentPage, max(self.model.layout.pages.count - 1, 0))
        let shift = Double(page) * layout.pageWidth
        return IconHitting.iconHit(
            pointX: Double(point.x) + shift,
            pointY: Double(point.y),
            page: page,
            layout: IconHitLayout(pages: self.model.layout.pages, grid: layout),
            folder: self.folderCard(shift: shift, layout: layout)
        )
    }

    private func folderCard(shift: Double, layout: LaunchGridLayout) -> FolderCardHit? {
        guard self.folderPanel != .zero, let folder = self.model.layout.folder(self.model.openFolderID ?? "") else { return nil }
        let metrics = Self.folderMetrics(layout: layout, appCount: folder.appIDs.count)
        return FolderCardHit(
            minX: Double(self.folderPanel.minX) + shift,
            minY: Double(self.folderPanel.minY),
            ids: folder.appIDs,
            tileSide: layout.iconSide,
            open: metrics
        )
    }

    private func iconDown(_ point: CGPoint, layout: LaunchGridLayout) {
        let hit = self.pressHit(at: point, layout: layout)
        let id: String?
        switch hit {
        case .grid(let value), .folder(let value):
            id = value
        case nil:
            id = nil
        }
        _ = self.iconPress.down(id: id, x: Double(point.x), y: Double(point.y))
        self.dragHome = point
        self.model.setPressedID(id)
    }

    private func iconDrag(_ point: CGPoint, layout: LaunchGridLayout) {
        switch self.iconPress.move(x: Double(point.x), y: Double(point.y)) {
        case .beginDrag:
            DispatchQueue.main.async {
                self.model.setPressedID(nil)
            }
            self.trackDragChanged(at: point, start: self.dragHome, layout: layout)
        case .move:
            self.trackDragChanged(at: point, start: self.dragHome, layout: layout)
        default:
            break
        }
    }

    private func iconUp(layout: LaunchGridLayout, overlaySize: CGSize) {
        self.model.notePointerReleased()
        self.model.setPressedID(nil)
        let outcome = self.iconPress.up()
        if self.dragReturn?.floating == true {
            return
        }
        switch outcome {
        case .launch(let id):
            if self.model.layout.folder(id) != nil {
                self.model.openFolder(id)
            } else {
                self.model.launch(id: id)
            }
        case .commit:
            guard !self.pointerHandoff.isTracking else { return }
            self.finishDrag(layout: layout, overlaySize: overlaySize)
        default:
            break
        }
    }

    private var gridHeldID: String? {
        if let dragReturn, dragReturn.homeHidden {
            return dragReturn.heldID
        }
        return reorder?.appID
    }

    /// The picture under the finger. Hidden once the drag has been let go, so a
    /// folder drop cannot leave that picture sitting on the icon now in the folder.
    private var showsFloatingDragTile: Bool {
        guard !dragSettled else { return false }
        return reorder != nil || folderDragID != nil || returningHome || absorbingIntoFolder
    }

    private var floatingDragAppID: String? {
        guard showsFloatingDragTile else { return nil }
        let id = reorder?.appID ?? folderDragID
        return id?.isEmpty == false ? id : nil
    }

    private var folderHeldID: String? {
        if let dragReturn, dragReturn.homeHidden {
            return dragReturn.heldID
        }
        if let floatingDragAppID {
            return floatingDragAppID
        }
        return folderDragID
    }

    private func slideDragHome(layout: LaunchGridLayout) {
        let heldID = self.reorder?.appID ?? self.folderDragID
        guard let heldID else { return }
        let start = self.finger
        let home = self.slotCentre(layout: layout) ?? start
        let slide = IconSlide.cancel(
            lastX: Double(start.x),
            lastY: Double(start.y),
            slotCenterX: Double(home.x),
            slotCenterY: Double(home.y)
        )
        _ = self.iconPress.escape()
        self.model.setPressedID(nil)
        self.armClock.stop()
        self.pointerHandoff.stop()
        let restored = self.reorder.map { session -> GridReorderSession in
            var session = session
            session.restoreOriginal()
            return session
        }
        let homeIndex = self.folderDragID == nil
            ? nil
            : self.model.layout.folder(self.model.openFolderID ?? "")?.appIDs.firstIndex(of: heldID)
        self.slideToken += 1
        let token = self.slideToken
        let motion = FolderNeighborSlide.forDrag(reduceMotion: self.reduceMotion, returningHome: true)
        switch motion {
        case .still:
            self.commitCancelReturn(heldID: heldID, restored: restored, homeIndex: homeIndex, end: slide.endX, endY: slide.endY)
            self.finishCancelReturn()
        case .easeOut(let seconds):
            withAnimation(.easeOut(duration: seconds), completionCriteria: .logicallyComplete) {
                self.commitCancelReturn(heldID: heldID, restored: restored, homeIndex: homeIndex, end: slide.endX, endY: slide.endY)
            } completion: {
                guard self.slideToken == token else { return }
                self.finishCancelReturn()
            }
        case .easeInOut(let seconds):
            withAnimation(.easeInOut(duration: seconds), completionCriteria: .logicallyComplete) {
                self.commitCancelReturn(heldID: heldID, restored: restored, homeIndex: homeIndex, end: slide.endX, endY: slide.endY)
            } completion: {
                guard self.slideToken == token else { return }
                self.finishCancelReturn()
            }
        }
    }

    private func commitCancelReturn(heldID: String, restored: GridReorderSession?, homeIndex: Int?, end: Double, endY: Double) {
        self.dragReturn = DragReturn.start(heldID: heldID)
        self.returningHome = true
        if let restored {
            self.reorder = restored
        }
        if let homeIndex {
            self.insertIndex = homeIndex
        }
        self.finger = CGPoint(x: end, y: endY)
        self.dropScale = 1
    }

    /// The floating tile has reached its slot. Reveal the real icon in that same update.
    private func finishCancelReturn() {
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            let done = self.dragReturn?.finished()
            self.dragReturn = done?.homeHidden == true ? done : nil
            self.returningHome = false
            self.reorder = nil
            self.folderDragID = nil
            self.dropScale = 1
            self.dropOpacity = 1
        }
        self.pointerHandoff.stop()
        self.armClock.stop()
        self.dragSettled = true
        self.releaseDragChrome()
        self.clearArmedDrag()
    }

    private func slotCentre(layout: LaunchGridLayout) -> CGPoint? {
        let id = self.reorder?.appID ?? self.folderDragID
        guard let id else { return nil }
        if let folder = self.model.layout.folder(self.model.openFolderID ?? ""),
           folder.appIDs.contains(id), self.folderPanel != .zero {
            let metrics = Self.folderMetrics(layout: layout, appCount: folder.appIDs.count)
            let index = folder.appIDs.firstIndex(of: id) ?? 0
            let box = FolderPanelMetrics.iconBox(
                index: index,
                appCount: folder.appIDs.count,
                progress: 1,
                tileSide: layout.iconSide,
                open: metrics
            )
            return CGPoint(x: self.folderPanel.minX + box.centerX, y: self.folderPanel.minY + box.centerY)
        }
        guard let path = self.model.layout.indexPath(of: id) else { return nil }
        let centre = IconSlot.centre(slot: path.slot, grid: layout)
        return CGPoint(x: centre.x, y: centre.y)
    }

    private func trackDragChanged(at point: CGPoint, start: CGPoint, layout: LaunchGridLayout) {
        if dragReturn?.floating == true || absorbingIntoFolder { return }
        if insertingIntoFolder != nil {
            finger = point
            dragLayout = layout
            trackInsertion(at: point, layout: layout)
            return
        }
        if folderHandoff {
            finger = point
            dragLayout = layout
            updateReorder(at: point, layout: layout)
            return
        }
        if model.openFolderID != nil && !holdOpenSuspended {
            trackFolderDrag(at: point, start: start, layout: layout)
            return
        }
        guard !model.isSearching, !isSwiping else { return }
        if reorder == nil {
            guard let id = iconID(at: start, layout: layout) else { return }
            slideToken += 1
            reorder = GridReorderSession(
                appID: id,
                layout: model.layout,
                page: model.currentPage
            )
            clearDropSignal()
            blockLaunch = true
            armClock.start()
            dragSettled = false
            resetDropAppearance()
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                dropScale = 1.12
            }
            model.beginHeldGridDrag(appID: id)
        }
        dragLayout = layout
        finger = point
        updateReorder(at: point, layout: layout)
    }

    private func finishDrag(layout: LaunchGridLayout, overlaySize: CGSize) {
        if self.absorbingIntoFolder { return }
        if self.dragReturn?.floating == true { return }
        if self.model.heldDrag.suppressCommit {
            self.abandonDragVisuals()
            return
        }
        switch self.model.resolveHoverRelease(insideContent: self.pointerIsInsideFolderContent(self.finger)) {
        case .none:
            self.abandonDragVisuals()
            return
        case .insert(let appID, let folderID, let index):
            self.model.commitFolderInsert(appID: appID, folderID: folderID, index: index)
            self.abandonDragVisuals()
            return
        case .moveInFolder(let appID, let folderID, let index):
            self.model.commitFolderReorder(appID: appID, folderID: folderID, index: index)
            self.abandonDragVisuals()
            return
        case .reorder:
            break
        }
        if self.folderDragID != nil && !self.folderHandoff {
            self.clearFolderDrag()
            return
        }
        if self.folderHandoff {
            if self.pointerHandoff.isTracking { return }
            self.finishHandoff()
            return
        }
        self.armClock.stop()
        if let reorder = self.reorder {
            if let armedTarget = self.armedTarget,
               self.model.layout.folder(armedTarget) != nil,
               self.model.openFolderID != armedTarget {
                self.absorbIntoClosedFolder(
                    appID: reorder.appID,
                    folderID: armedTarget,
                    layout: layout,
                    overlaySize: overlaySize
                )
                return
            }
            if let armedTarget = self.armedTarget {
                self.model.group(draggedAppID: reorder.appID, targetID: armedTarget)
            } else {
                self.model.commitReorder(reorder.preview, page: reorder.page)
            }
        }
        let session = self.reorder
        self.releaseDragChrome()
        self.settleReleasedIcon(session, layout: layout)
        self.clearArmedDrag()
    }

    /// Search and an open folder stay until the fade-out ends, so this waits with them.
    /// A reopen runs it before the next open is shown.
    private func releaseDismissedChromeIfNeeded() {
        guard overlayDismissalPending else { return }
        overlayDismissalPending = false
        if pendingClosedDrop != nil {
            finishClosedFolderDrop()
        }
        returningHome = false
        releaseDragChrome()
    }

    /// Zoom and fade the icon page as one layer. Reduce Motion leaves it still; the window alpha is the cross-fade.
    private func applyIconPhase(_ phase: GridFade.Phase, from old: GridFade.Phase) {
        guard phase != appliedIconPhase else { return }
        appliedIconPhase = phase
        if reduceMotion {
            iconMotion += 1
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) {
                iconPageScale = 1
                iconPageOpacity = 1
            }
            return
        }
        switch phase {
        case .opening:
            let fresh = old == .closed
            let delay = GridFade.delay(fresh: fresh, reduceMotion: false)
            let duration = GridFade.iconDuration(opening: true, fresh: fresh, reduceMotion: false)
            iconMotion += 1
            let motion = iconMotion
            if fresh {
                var snap = Transaction()
                snap.disablesAnimations = true
                withTransaction(snap) {
                    iconPageScale = CGFloat(GridFade.iconScale)
                    iconPageOpacity = 0
                }
            }
            if delay > 0 {
                // The lead-in is the icon delay. This does not read the event queue.
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    self.revealIconPage(motion: motion, duration: duration)
                }
            } else {
                revealIconPage(motion: motion, duration: duration)
            }
        case .closing:
            iconMotion += 1
            let duration = model.closeStyle == .launch
                ? GridFade.launchCloseDuration
                : GridFade.iconDuration(opening: false, fresh: false, reduceMotion: false)
            withAnimation(.easeIn(duration: duration)) {
                iconPageScale = CGFloat(GridFade.iconScale)
                iconPageOpacity = 0
            }
        case .open:
            iconMotion += 1
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) {
                iconPageScale = 1
                iconPageOpacity = 1
            }
        case .closed:
            iconMotion += 1
        }
    }

    private func revealIconPage(motion: Int, duration: Double) {
        guard motion == iconMotion else { return }
        withAnimation(.easeOut(duration: duration)) {
            iconPageScale = 1
            iconPageOpacity = 1
        }
    }

    /// Hover-insert must not keep blocking clicks after the pointer is up.
    private func releaseDragChrome() {
        insertingIntoFolder = nil
        showingInsertionGap = false
        insertionAnchor = .null
        folderClickGate.endDrag()
        if !holdDismiss {
            holdOpenSuspended = false
        }
    }

    private func clearDropSignal() {
        dropTarget = nil
        dropPhase = nil
        armedTarget = nil
        folderMake.reset()
    }

    private func clearArmedDrag() {
        clearDropSignal()
        holdOpen.reset()
        DispatchQueue.main.async {
            blockLaunch = false
        }
    }

    private func draggedPicture(at point: CGPoint, layout: LaunchGridLayout) -> (x: Double, y: Double) {
        DraggedIconPoint.pictureCenter(
            pointerX: Double(point.x),
            pointerY: Double(point.y),
            labelHeight: layout.labelHeight,
            labelGap: layout.iconLabelGap,
            scale: Double(dropScale)
        )
    }

    /// An existing folder still opens after a one-second hold, including on its label.
    private func folderOpenTarget(
        draggedIsFolder: Bool,
        atEdge: Bool,
        picture: (x: Double, y: Double),
        items: [GridBackCore.GridItem],
        layout: LaunchGridLayout
    ) -> String? {
        guard !draggedIsFolder, !atEdge else { return nil }
        if let dropTarget, model.layout.folder(dropTarget) != nil {
            return dropTarget
        }
        guard let slot = layout.hitSlot(x: picture.x, y: picture.y),
              items.indices.contains(slot),
              case .folder(let id) = items[slot] else { return nil }
        return id
    }

    private func updateReorder(at point: CGPoint, layout: LaunchGridLayout) {
        guard dragReturn?.floating != true else { return }
        guard var session = reorder else { return }
        let edge = GridDragResolver.pageEdge(
            x: Double(point.x),
            overlayWidth: layout.pageWidth,
            leading: model.screenReserve.left,
            trailing: model.screenReserve.right
        )
        let pageItems = session.preview.pages.indices.contains(session.page) ? session.preview.pages[session.page] : []
        let draggedIsFolder = model.layout.folder(session.appID) != nil
        let now = Date().timeIntervalSinceReferenceDate
        let picture = draggedPicture(at: point, layout: layout)
        if edge != nil {
            clearDropSignal()
            session.hover(slot: nil, edge: edge)
        } else {
            let sample = folderMake.sample(
                now: now,
                x: picture.x,
                y: picture.y,
                draggedID: session.appID,
                draggedIsFolder: draggedIsFolder,
                items: pageItems,
                layout: layout,
                hapticsEnabled: model.folderDropHaptic,
                dwellSeconds: FolderDrop.dwell(
                    environmentValue: ProcessInfo.processInfo.environment[FolderDrop.dwellEnvironmentKey]
                )
            )
            if sample.fireHaptic {
                FolderDropFeedback.play()
            }
            switch sample.action {
            case .holdTarget(let targetID, let phase):
                dropTarget = targetID
                dropPhase = phase
                armedTarget = phase == .ready ? targetID : nil
            case .keep:
                dropTarget = nil
                dropPhase = nil
                armedTarget = nil
            case .reorder(let slot):
                dropTarget = nil
                dropPhase = nil
                armedTarget = nil
                session.hover(slot: slot, edge: nil)
            }
        }
        if !holdOpenSuspended {
            let openTarget = folderOpenTarget(
                draggedIsFolder: draggedIsFolder,
                atEdge: edge != nil,
                picture: picture,
                items: pageItems,
                layout: layout
            )
            let decision = holdOpen.sample(now: now, targetID: openTarget, targetIsExistingFolder: openTarget != nil)
            if case .open(let folderID) = decision, insertingIntoFolder == nil {
                session.restoreOriginal()
                insertingIntoFolder = folderID
                folderClickGate.beginHoverInsertion()
                insertIndex = 0
                showingInsertionGap = false
                insertionAnchor = tileAnchor(folderID, layout: layout)
                clearDropSignal()
                holdDismiss = false
                // Open outside the reorder animation. The cover then paints
                // the closed tile first and grows, the same as a click.
                var openNow = Transaction()
                openNow.disablesAnimations = true
                withTransaction(openNow) {
                    model.beginHeldInsertion(folderID: folderID, index: 0)
                    model.openFolder(folderID)
                }
            }
        }
        withAnimation(.easeInOut(duration: GridReorderMotion.displacedDuration)) {
            reorder = session
        }
    }

    private func trackInsertion(at point: CGPoint, layout: LaunchGridLayout) {
        guard let folderID = insertingIntoFolder,
              let folder = model.layout.folder(folderID),
              let appID = reorder?.appID else { return }
        if FolderInsertionGate.shouldClose(
            x: Double(point.x),
            y: Double(point.y),
            panelReady: folderPanel != .zero,
            panelMinX: Double(folderPanel.minX),
            panelMinY: Double(folderPanel.minY),
            panelMaxX: Double(folderPanel.maxX),
            panelMaxY: Double(folderPanel.maxY),
            anchorMinX: Double(insertionAnchor.minX),
            anchorMinY: Double(insertionAnchor.minY),
            anchorMaxX: Double(insertionAnchor.maxX),
            anchorMaxY: Double(insertionAnchor.maxY)
        ) {
            exitHoldOpen(at: point, layout: layout)
            return
        }
        guard pointerIsInsideFolderContent(point) else {
            showingInsertionGap = false
            return
        }
        showingInsertionGap = true
        let metrics = Self.folderMetrics(layout: layout, appCount: folder.appIDs.count + (folder.appIDs.contains(appID) ? 0 : 1))
        let originX = folderPanel == .zero ? layout.contentCenterX - metrics.width / 2 : Double(folderPanel.minX)
        let originY = folderPanel == .zero ? 0 : Double(folderPanel.minY)
        insertIndex = FolderPanelMetrics.insertionIndex(
            localX: Double(point.x) - originX,
            localY: Double(point.y) - originY,
            slotCount: folder.appIDs.count + (folder.appIDs.contains(appID) ? 0 : 1),
            open: metrics
        )
        model.updateHeldInsertion(index: insertIndex)
    }

    private func exitHoldOpen(at point: CGPoint, layout: LaunchGridLayout) {
        insertingIntoFolder = nil
        insertionAnchor = .null
        showingInsertionGap = false
        model.leaveHeldInsertion()
        holdOpen.reset()
        clearDropSignal()
        holdOpenSuspended = true
        holdDismiss = true
        folderClosePulse += 1
        if var session = reorder {
            session.restoreOriginal()
            reorder = session
        }
        updateReorder(at: point, layout: layout)
        armedTarget = nil
    }

    private func arrangedFolderIDs(_ folder: AppFolder) -> [String] {
        let pending: (appID: String, index: Int)? = {
            if showingInsertionGap, insertingIntoFolder == folder.id, let appID = reorder?.appID {
                return (appID, insertIndex)
            }
            if !folderHandoff, let appID = folderDragID, folder.id == model.openFolderID, folder.appIDs.contains(appID) {
                return (appID, insertIndex)
            }
            return nil
        }()
        return FolderEditing.openFolderRows(
            savedAppIDs: folder.appIDs,
            pendingAppID: pending?.appID,
            pendingIndex: pending?.index,
            floatingAppID: floatingDragAppID
        )
    }

    private func pointerIsInsideFolderContent(_ point: CGPoint) -> Bool {
        FolderInsertionGate.isInsideContent(
            x: Double(point.x),
            y: Double(point.y),
            panelReady: folderPanel != .zero && insertingIntoFolder != nil,
            panelMinX: Double(folderPanel.minX),
            panelMinY: Double(folderPanel.minY),
            panelMaxX: Double(folderPanel.maxX),
            panelMaxY: Double(folderPanel.maxY)
        )
    }

    private static func folderMetrics(layout: LaunchGridLayout, appCount: Int) -> FolderOpenMetrics {
        FolderPanelMetrics.openMetrics(
            gridWidth: layout.gridWidth,
            columns: layout.columns,
            columnStride: layout.columnStride,
            rowStride: layout.rowStride,
            iconSide: layout.iconSide,
            overlayWidth: layout.pageWidth,
            availableHeight: layout.gridHeight,
            appCount: appCount
        )
    }

    private func iconID(at point: CGPoint, layout: LaunchGridLayout) -> String? {
        guard let slot = layout.hitSlot(x: Double(point.x), y: Double(point.y)) else { return nil }
        let pages = model.layout.pages
        let page = min(model.currentPage, max(pages.count - 1, 0))
        guard pages.indices.contains(page), slot < pages[page].count else { return nil }
        return pages[page][slot].id
    }

    private func handleScroll(_ event: NSEvent, pageWidth: Double, pageCount: Int) -> Bool {
        guard model.isOverlayVisible, !model.isSearching, reorder == nil, pageCount > 0 else {
            if fingerDown {
                fingerDown = false
                settleGeneration += 1
                isSwiping = false
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    self.visualPage = CGFloat(self.model.currentPage)
                }
            }
            swipe.reset()
            return false
        }
        guard event.hasPreciseScrollingDeltas else { return false }
        if event.momentumPhase != [] {
            return true
        }
        let phase = event.phase
        if phase.contains(.cancelled) {
            guard fingerDown else {
                swipe.reset()
                return true
            }
            swipe.add(
                deltaX: Double(event.scrollingDeltaX),
                deltaY: Double(event.scrollingDeltaY),
                time: event.timestamp
            )
            let velocity = swipe.velocityX()
            fingerDown = false
            settle(on: model.currentPage, velocityX: velocity, pageWidth: pageWidth)
            return true
        }
        if phase.contains(.began) {
            settleGeneration += 1
            swipe.reset()
            swipeOrigin = Double(visualPage)
            fingerDown = true
            isSwiping = true
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.visualPage = CGFloat(self.swipeOrigin)
            }
        }
        if phase.contains(.began) || phase.contains(.changed) || phase.contains(.stationary) {
            guard fingerDown else { return true }
            swipe.add(
                deltaX: Double(event.scrollingDeltaX),
                deltaY: Double(event.scrollingDeltaY),
                time: event.timestamp
            )
            guard swipe.isMostlyHorizontal || abs(swipe.translationX) > 12 else { return true }
            isSwiping = true
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.visualPage = CGFloat(PageSnap.visualPage(
                    currentPage: self.swipeOrigin,
                    pageCount: pageCount,
                    translationX: self.swipe.translationX,
                    pageWidth: pageWidth
                ))
            }
            return true
        }
        if phase.contains(.ended) {
            guard fingerDown else {
                swipe.reset()
                return true
            }
            swipe.add(
                deltaX: Double(event.scrollingDeltaX),
                deltaY: Double(event.scrollingDeltaY),
                time: event.timestamp
            )
            let horizontal = swipe.isMostlyHorizontal
            let velocity = swipe.velocityX()
            let translation = swipe.translationX
            fingerDown = false
            let destination = horizontal
                ? PageSnap.destination(
                    currentPage: model.currentPage,
                    pageCount: pageCount,
                    translationX: translation,
                    velocityX: velocity,
                    pageWidth: pageWidth
                )
                : model.currentPage
            settle(on: destination, velocityX: velocity, pageWidth: pageWidth)
            return true
        }
        return false
    }

    private func trackFolderDrag(at point: CGPoint, start: CGPoint, layout: LaunchGridLayout) {
        guard dragReturn?.floating != true else { return }
        if folderDragID == nil {
            guard let folder = model.layout.folder(model.openFolderID ?? ""),
                  let id = folderAppID(at: start, folder: folder, layout: layout) else { return }
            slideToken += 1
            folderDragID = id
            let startIndex = folder.appIDs.firstIndex(of: id) ?? 0
            insertIndex = startIndex
            model.beginHeldFolderDrag(appID: id, folderID: folder.id, index: startIndex)
            dragSettled = false
            blockLaunch = true
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                dropScale = 1.12
            }
            pointerHandoff.onMove = { [self] point in
                guard self.dragReturn?.floating != true else { return }
                self.finger = point
                self.dragLayout = layout
                if self.folderHandoff {
                    self.updateReorder(at: point, layout: layout)
                } else {
                    self.trackInsideFolderReorder(at: point, layout: layout)
                    self.beginFolderHandoffIfNeeded(at: point, layout: layout)
                }
            }
            pointerHandoff.onUp = { [self] _ in
                guard self.dragReturn?.floating != true else { return }
                if self.folderHandoff {
                    self.finishHandoff()
                } else {
                    self.commitInsideFolderDropIfNeeded()
                    self.clearFolderDrag()
                }
            }
            pointerHandoff.start()
        }
        finger = point
        dragLayout = layout
        trackInsideFolderReorder(at: point, layout: layout)
        beginFolderHandoffIfNeeded(at: point, layout: layout)
    }

    /// The held app stays in the folder count, so a one-row panel and a taller one share this gap.
    private func trackInsideFolderReorder(at point: CGPoint, layout: LaunchGridLayout) {
        guard dragReturn?.floating != true else { return }
        guard folderDragID != nil, !folderHandoff, folderPanel != .zero,
              let folder = model.layout.folder(model.openFolderID ?? "") else { return }
        let metrics = Self.folderMetrics(layout: layout, appCount: folder.appIDs.count)
        let index = FolderPanelMetrics.insertionIndex(
            localX: Double(point.x) - Double(folderPanel.minX),
            localY: Double(point.y) - Double(folderPanel.minY),
            slotCount: folder.appIDs.count,
            open: metrics
        )
        insertIndex = index
        model.updateHeldFolderIndex(index)
    }

    private func commitInsideFolderDropIfNeeded() {
        guard !model.heldDrag.suppressCommit else { return }
        guard case .insideFolder = model.heldDrag.phase else { return }
        guard case .moveInFolder(let appID, let folderID, let index) = model.resolveHoverRelease(
            insideContent: pointerIsInsideFolderContent(finger)
        ) else { return }
        model.commitFolderReorder(appID: appID, folderID: folderID, index: index)
    }

    private func beginFolderHandoffIfNeeded(at point: CGPoint, layout: LaunchGridLayout) {
        guard let id = folderDragID, !folderHandoff, folderPanel != .zero else { return }
        let left = FolderPanelExit.hasLeft(
            x: Double(point.x),
            y: Double(point.y),
            minX: Double(folderPanel.minX),
            minY: Double(folderPanel.minY),
            maxX: Double(folderPanel.maxX),
            maxY: Double(folderPanel.maxY)
        )
        guard left else { return }
        let page = min(model.currentPage, max(model.layout.pages.count - 1, 0))
        let count = model.layout.pages.indices.contains(page) ? model.layout.pages[page].count : 0
        let slot = layout.insertionSlot(x: Double(point.x), y: Double(point.y), itemCount: count) ?? count
        let extracted = FolderEditing.moveAppOut(layout: model.layout, appID: id, toPage: page, toSlot: slot)
        folderHandoff = true
        clearDropSignal()
        armClock.start()
        model.noteHeldExtracted()
        reorder = GridReorderSession(appID: id, layout: extracted, page: page)
        updateReorder(at: point, layout: layout)
    }

    private func abandonDragVisuals() {
        pointerHandoff.stop()
        dragReturn = nil
        returningHome = false
        closedDropToken += 1
        pendingClosedDrop = nil
        absorbingIntoFolder = false
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            reorder = nil
            folderDragID = nil
        }
        folderHandoff = false
        dragSettled = true
        resetDropAppearance()
        armClock.stop()
        releaseDragChrome()
        clearArmedDrag()
    }

    /// The folder tile is closed. The icon shrinks into that tile, and the folder saves the app afterwards.
    private func absorbIntoClosedFolder(appID: String, folderID: String, layout: LaunchGridLayout, overlaySize: CGSize) {
        let flight = closedFolderFlight(folderID: folderID, layout: layout, overlaySize: overlaySize)
        releaseDragChrome()
        clearArmedDrag()
        if reduceMotion {
            model.group(draggedAppID: appID, targetID: folderID)
            reorder = nil
            folderDragID = nil
            return
        }
        closedDropToken += 1
        let token = closedDropToken
        pendingClosedDrop = PendingClosedDrop(appID: appID, folderID: folderID)
        absorbingIntoFolder = true
        withAnimation(.easeIn(duration: FolderDropFlight.duration)) {
            finger = CGPoint(x: flight.centerX, y: flight.centerY)
            dropScale = CGFloat(flight.scale)
            dropOpacity = flight.opacity
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + FolderDropFlight.duration) {
            guard closedDropToken == token else { return }
            finishClosedFolderDrop()
        }
    }

    /// The point the icon would occupy if this closed folder were open, and the tile it should use instead.
    private func closedFolderFlight(folderID: String, layout: LaunchGridLayout, overlaySize: CGSize) -> FolderDropFlight {
        let tile = folderTileCenter(
            folderID,
            layout: layout,
            overlaySize: overlaySize,
            onPage: reorder?.page ?? model.currentPage
        )
        let count = (model.layout.folder(folderID)?.appIDs.count ?? 0) + 1
        let metrics = Self.folderMetrics(layout: layout, appCount: count)
        let box = FolderPanelMetrics.iconBox(
            index: count - 1,
            appCount: count,
            progress: 1,
            tileSide: layout.iconSide,
            open: metrics
        )
        return FolderDropFlight.choose(
            folderIsOpen: false,
            tileCenterX: Double(tile.x),
            tileCenterY: Double(tile.y),
            openSlotCenterX: layout.contentCenterX - metrics.width / 2 + box.centerX,
            openSlotCenterY: overlaySize.height / 2 - metrics.height / 2 + box.centerY
        )
    }

    private func finishClosedFolderDrop() {
        guard let pending = pendingClosedDrop else { return }
        pendingClosedDrop = nil
        closedDropToken += 1
        model.group(draggedAppID: pending.appID, targetID: pending.folderID)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            absorbingIntoFolder = false
            reorder = nil
            folderDragID = nil
            dropScale = 1
            dropOpacity = 1
        }
    }

    private func resetDropAppearance() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dropScale = 1
            dropOpacity = 1
        }
    }

    private func settleReleasedIcon(_ session: GridReorderSession?, layout: LaunchGridLayout) {
        let appID = session?.appID
        let insideFolder = appID.map { id in
            model.layout.folders.contains { $0.appIDs.contains(id) }
        } ?? false
        let matchesOrigin: Bool = {
            guard let session else { return false }
            guard let previewPath = session.preview.indexPath(of: session.appID),
                  let originalPath = session.original.indexPath(of: session.appID) else {
                return false
            }
            return previewPath.page == originalPath.page && previewPath.slot == originalPath.slot
        }()
        guard FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: insideFolder,
            previewMatchesOrigin: matchesOrigin,
            reduceMotion: reduceMotion
        ), let session else {
            reorder = nil
            folderDragID = nil
            returningHome = false
            return
        }
        let home = folderTileCenter(
            session.appID,
            layout: layout,
            overlaySize: CGSize(width: layout.pageWidth, height: layout.gridHeight)
        )
        returningHome = true
        withAnimation(.easeInOut(duration: GridReorderMotion.displacedDuration)) {
            finger = home
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + GridReorderMotion.displacedDuration) {
            guard returningHome else { return }
            returningHome = false
            reorder = nil
            folderDragID = nil
        }
    }

    private func folderAppID(at point: CGPoint, folder: AppFolder, layout: LaunchGridLayout) -> String? {
        guard folderPanel != .zero else { return nil }
        let metrics = Self.folderMetrics(layout: layout, appCount: folder.appIDs.count)
        return FolderPanelMetrics.hitAppID(
            localX: Double(point.x) - Double(folderPanel.minX),
            localY: Double(point.y) - Double(folderPanel.minY),
            ids: folder.appIDs,
            tileSide: layout.iconSide,
            open: metrics
        )
    }

    private func finishHandoff() {
        guard folderHandoff, !dragSettled else { return }
        if dragReturn?.floating == true { return }
        if model.heldDrag.suppressCommit {
            abandonDragVisuals()
            return
        }
        let sourceFolderID = model.heldDrag.sourceFolderID
        let armedFolderDrop = armedTarget
        let outcome = model.completeHeldDrag()
        dragSettled = true
        pointerHandoff.stop()
        switch outcome {
        case .insert(let appID, let folderID, let index):
            model.commitFolderInsert(appID: appID, folderID: folderID, index: index)
        case .moveInFolder(let appID, let folderID, let index):
            model.commitFolderReorder(appID: appID, folderID: folderID, index: index)
        case .reorder:
            guard let reorder else { break }
            if let armedFolderDrop, commitArmedDrop(reorder: reorder, targetID: armedFolderDrop) {
                break
            }
            let reveal = FolderEditing.dissolveSingleAppFolder(
                layout: reorder.preview,
                folderID: sourceFolderID ?? ""
            )
            model.commitReorder(reveal.layout, page: reorder.page, focusAppID: reveal.revealedAppID)
        case .none:
            break
        }
        reorder = nil
        clearFolderDrag()
        armClock.stop()
    }

    /// A half-second hold on an icon combines with it. Anything shorter is a grid move.
    private func commitArmedDrop(reorder: GridReorderSession, targetID: String) -> Bool {
        let grouped = FolderEditing.group(
            layout: reorder.preview,
            draggedAppID: reorder.appID,
            targetID: targetID
        )
        guard grouped != reorder.preview else { return false }
        model.commitReorder(grouped, page: reorder.page)
        if let created = FolderEditing.createdFolderID(before: reorder.preview, after: grouped) {
            model.openFolder(created)
        }
        return true
    }

    private func clearFolderDrag() {
        folderDragID = nil
        folderHandoff = false
        pointerHandoff.stop()
        releaseDragChrome()
        DispatchQueue.main.async {
            blockLaunch = false
        }
    }

    private func tileAnchor(_ id: String, layout: LaunchGridLayout) -> CGRect {
        let center = folderTileCenter(id, layout: layout, overlaySize: CGSize(width: layout.pageWidth, height: layout.gridHeight))
        let side = layout.iconSide
        return CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    private func folderTileCenter(_ id: String, layout: LaunchGridLayout, overlaySize: CGSize, onPage: Int? = nil) -> CGPoint {
        let page = onPage ?? model.currentPage
        guard let path = model.layout.indexPath(of: id), path.page == page else {
            return CGPoint(x: overlaySize.width / 2, y: overlaySize.height / 2)
        }
        let pageLeft = overlaySize.width / 2 - layout.pageWidth / 2
        let pageTop = layout.originY
        let iconLift = (layout.labelHeight + layout.iconLabelGap) / 2
        return CGPoint(
            x: pageLeft + layout.originX + layout.columnCenter(path.slot),
            y: pageTop + layout.rowCenter(path.slot) - iconLift
        )
    }

    private func draggedTile(_ id: String, iconSide: CGFloat) -> some View {
        if let folder = model.layout.folder(id) {
            return AnyView(
                FolderTile(
                    name: folder.name,
                    icons: folder.appIDs.prefix(9).map { model.iconImages[$0] },
                    iconSide: iconSide,
                    labelWidth: iconSide + 24,
                    armed: false,
                    accessibilityID: InterfaceIdentifiers.folder(folder.id)
                ) {}
            )
        }
        return AnyView(
            AppIconButton(
                title: model.appsByID[id]?.displayName ?? id,
                image: model.iconImages[id],
                iconSide: iconSide,
                accessibilityID: InterfaceIdentifiers.tile(bundleID: model.appsByID[id]?.bundleIdentifier ?? id)
            ) {}
        )
    }

    private func turnToPage(_ page: Int, pageWidth: Double) {
        guard model.openFolderID == nil, !model.layout.pages.isEmpty else { return }
        let clamped = min(max(page, 0), model.layout.pages.count - 1)
        fingerDown = false
        swipe.reset()
        settleGeneration += 1
        isSwiping = false
        if model.currentPage == clamped {
            guard abs(Double(visualPage) - Double(clamped)) > 0.001 else { return }
            settleTarget = clamped
            animateVisual(to: clamped, pageWidth: pageWidth, velocityX: 0, generation: settleGeneration)
            return
        }
        model.selectPage(clamped)
    }

    /// Arrow keys, dots, and an icon dragged to the screen edge. Same spring as a swipe, with no finger speed.
    private func followPage(_ page: Int, pageWidth: Double) {
        fingerDown = false
        swipe.reset()
        settleGeneration += 1
        isSwiping = false
        settleTarget = page
        animateVisual(to: page, pageWidth: pageWidth, velocityX: 0, generation: settleGeneration)
    }

    private func settle(on page: Int, velocityX: Double, pageWidth: Double) {
        let last = max(model.layout.pages.count - 1, 0)
        let clamped = min(max(page, 0), last)
        fingerDown = false
        swipe.reset()
        settleGeneration += 1
        let generation = settleGeneration
        settleTarget = clamped
        isSwiping = true
        model.selectPage(clamped)
        animateVisual(to: clamped, pageWidth: pageWidth, velocityX: velocityX, generation: generation)
    }

    private func animateVisual(to page: Int, pageWidth: Double, velocityX: Double, generation: Int) {
        let target = CGFloat(page)
        let remainingPoints = abs(Double(target - visualPage)) * pageWidth
        if pageWidth <= 0 || remainingPoints < PageSnap.settleSnapDistance {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.visualPage = target
            }
            if generation == settleGeneration {
                isSwiping = false
            }
            return
        }

        let pagesPerSecond = -velocityX / pageWidth
        let remainingPages = Double(target - visualPage)
        let inherited = reduceMotion
            ? 0
            : PageSnap.settleInitialVelocity(
                pagesPerSecond: pagesPerSecond,
                remainingPages: remainingPages,
                pageWidth: pageWidth
            )
        let animation: Animation = reduceMotion
            ? .easeOut(duration: PageSnap.reduceMotionSettleDuration)
            : .interpolatingSpring(
                duration: PageSnap.settleSpringDuration,
                bounce: 0,
                initialVelocity: inherited
            )
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            self.visualPage = target
        } completion: {
            guard generation == self.settleGeneration else { return }
            self.isSwiping = false
        }
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color, in: Capsule())
            .shadow(radius: 8, y: 2)
    }
}

struct QuitNote: View {
    var text: String
    var foreground: Color
    var background: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opacity: Double = 1

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: 360)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(background, in: Capsule())
            .opacity(opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.updatesFrequently)
            .onAppear {
                guard !reduceMotion else { return }
                let fade = 0.4
                let delay = max(0, QuitConfirmation.window - fade)
                withAnimation(.easeOut(duration: fade).delay(delay)) {
                    opacity = 0
                }
            }
    }
}

private struct PendingClosedDrop: Equatable {
    var appID: String
    var folderID: String
}

private final class PointerHandoff: ObservableObject {
    var onMove: ((CGPoint) -> Void)?
    var onUp: ((CGPoint) -> Void)?
    private var monitor: Any?
    var isTracking: Bool { monitor != nil }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, let window = event.window else { return event }
            let height = window.contentView?.bounds.height ?? window.frame.height
            let point = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
            if event.type == .leftMouseUp {
                self.onUp?(point)
                self.stop()
            } else {
                self.onMove?(point)
            }
            return event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

private enum FolderDropFeedback {
    static func play() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

private final class ArmClock: ObservableObject {
    @Published private(set) var tick = 0
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick += 1
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

private struct FolderCover: View {
    @ObservedObject var model: GridBackModel
    var folder: AppFolder
    var arrangedIDs: [String]
    var layout: LaunchGridLayout
    var tileCenter: CGPoint
    var restCenterX: CGFloat
    var reduceMotion: Bool
    var collapse: Bool
    var closePulse: Int = 0
    var passesDragThrough: Bool
    var suppressLaunch: Bool
    var returningHome: Bool
    @Binding var gridChromeVisible: Bool
    @Binding var iconFrames: [String: CGRect]
    @Binding var panelFrame: CGRect
    var hiddenID: String?
    @Environment(\.ink) private var ink
    @State private var name: String = ""
    @State private var revealed = false
    @State private var titleShown = false
    @State private var closing = false
    @State private var seenClosePulse: Int?
    @FocusState private var nameFocused: Bool

    var body: some View {
        GeometryReader { overlay in
            let center = CGPoint(x: restCenterX, y: overlay.size.height / 2)
            let metrics = FolderPanelMetrics.openMetrics(
                gridWidth: layout.gridWidth,
                columns: layout.columns,
                columnStride: layout.columnStride,
                rowStride: layout.rowStride,
                iconSide: layout.iconSide,
                overlayWidth: overlay.size.width,
                availableHeight: layout.gridHeight,
                appCount: max(arrangedIDs.count, 1)
            )
            let morphs = FolderMorph.morphsGeometry(reduceMotion: reduceMotion)
            let progress = morphs ? (revealed ? 1.0 : 0.0) : 1.0
            let cardOpacity = morphs ? 1.0 : (revealed ? 1.0 : 0.0)
            let shape = FolderPanelMetrics.shape(
                progress: progress,
                tileSide: layout.iconSide,
                tileCenterX: tileCenter.x,
                tileCenterY: tileCenter.y,
                open: metrics,
                openCenterX: center.x,
                openCenterY: center.y
            )
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { beginClose() }
                card(metrics: metrics, shape: shape, progress: progress)
                    .opacity(cardOpacity)
                    .position(x: shape.centerX, y: shape.centerY)
                title
                    .position(x: center.x, y: center.y - metrics.height / 2 - 28)
                    .opacity(titleShown ? 1 : 0)
            }
            .allowsHitTesting(!collapse && !passesDragThrough)
        }
        .onChange(of: collapse) { _, shouldCollapse in
            if shouldCollapse { beginClose() }
        }
        .onChange(of: closePulse) { _, pulse in
            guard let seenClosePulse, pulse != seenClosePulse else {
                seenClosePulse = pulse
                return
            }
            beginClose()
        }
        .onAppear {
            seenClosePulse = closePulse
            name = folder.name
            beginReveal()
        }
    }

    private var title: some View {
        TextField(AppFolder.defaultName, text: $name)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(ink.label.color)
            .gridTextShadow(ink.folderTitleShadow)
            .frame(maxWidth: 280)
            .focused($nameFocused)
            .onSubmit { commitName() }
            .onDisappear { commitName() }
    }

    private var neighborAnimation: Animation? {
        switch FolderNeighborSlide.forDrag(reduceMotion: reduceMotion, returningHome: returningHome) {
        case .still:
            return nil
        case .easeInOut(let seconds):
            return .easeInOut(duration: seconds)
        case .easeOut(let seconds):
            return .easeOut(duration: seconds)
        }
    }

    private func card(metrics: FolderOpenMetrics, shape: FolderContainerShape, progress: Double) -> some View {
        let radius = shape.cornerRadius
        return ZStack(alignment: .topLeading) {
            ForEach(Array(arrangedIDs.enumerated()), id: \.element) { index, id in
                let icon = FolderPanelMetrics.iconBox(
                    index: index,
                    appCount: arrangedIDs.count,
                    progress: progress,
                    tileSide: layout.iconSide,
                    open: metrics
                )
                let shown = id != hiddenID && (index < 9 || progress > 0.01)
                iconImage(model.iconImages[id], side: icon.side)
                    .scaleEffect(model.pressedID == id ? 1.06 : 1)
                    .shadow(
                        color: ink.iconShadow.color.color,
                        radius: CGFloat(ink.iconShadow.radius),
                        y: CGFloat(ink.iconShadow.y)
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(model.appsByID[id]?.displayName ?? id)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier(InterfaceIdentifiers.tile(bundleID: model.appsByID[id]?.bundleIdentifier ?? id))
                    .accessibilityAction {
                        guard self.hiddenID == nil, !self.suppressLaunch else { return }
                        self.model.launch(id: id)
                    }
                .position(x: icon.centerX, y: icon.centerY)
                .opacity(shown ? 1 : 0)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: FolderIconFramesKey.self,
                            value: [id: geo.frame(in: .named("overlay"))]
                        )
                    }
                }
                Text(model.appsByID[id]?.displayName ?? id)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.label.color)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: max(icon.side + 12, 64))
                    .gridTextShadow(ink.labelShadow)
                    .position(x: icon.centerX, y: icon.centerY + icon.side / 2 + 18)
                    .opacity(id == hiddenID ? 0 : progress)
            }
        }
        .animation(neighborAnimation, value: arrangedIDs)
        .frame(width: shape.width, height: shape.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .gridBackGlass(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
        .background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: FolderPanelFrameKey.self,
                    value: geo.frame(in: .named("overlay"))
                )
            }
        }
        .onPreferenceChange(FolderIconFramesKey.self) { iconFrames = $0 }
        .onPreferenceChange(FolderPanelFrameKey.self) { panelFrame = $0 }
    }

    private func iconImage(_ image: NSImage?, side: Double) -> some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: side * 0.55))
                    .foregroundStyle(ink.quiet.color)
            }
        }
        .frame(width: side, height: side)
    }

    /// Paint the closed tile, or the hidden open card, before the motion starts.
    /// A spring-loaded open used to land on the wide card in one frame because
    /// the reveal ran in the same turn as the drag update.
    private func beginReveal() {
        guard !closing else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            revealed = false
            titleShown = false
        }
        DispatchQueue.main.async {
            guard !self.closing else { return }
            if self.reduceMotion {
                withAnimation(.easeOut(duration: FolderMorph.reduceMotionDuration)) {
                    self.revealed = true
                    self.titleShown = true
                    self.gridChromeVisible = false
                }
            } else {
                withAnimation(.easeOut(duration: FolderMorph.duration)) {
                    self.revealed = true
                }
                withAnimation(.easeOut(duration: FolderMorph.titleDuration)) {
                    self.titleShown = true
                    self.gridChromeVisible = false
                }
            }
        }
    }

    private func beginClose() {
        if closing {
            model.closeFolder()
            return
        }
        closing = true
        let duration = FolderMorph.closeDuration(reduceMotion: reduceMotion)
        let curve: Animation = reduceMotion
            ? .easeOut(duration: duration)
            : .easeIn(duration: duration)
        withAnimation(curve, completionCriteria: .logicallyComplete) {
            revealed = false
            titleShown = false
            gridChromeVisible = true
        } completion: {
            model.closeFolder()
        }
    }

    private func commitName() {
        model.renameFolder(folder.id, to: name)
        nameFocused = false
    }
}

private struct FolderIconFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct FolderPanelFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

private struct IconPressCatcher: NSViewRepresentable {
    var hit: (CGPoint) -> Bool
    var onDown: (CGPoint) -> Void
    var onDrag: (CGPoint) -> Void
    var onUp: () -> Void

    func makeNSView(context: Context) -> IconPressView {
        let view = IconPressView()
        view.hit = hit
        view.onDown = onDown
        view.onDrag = onDrag
        view.onUp = onUp
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: IconPressView, context: Context) {
        view.hit = self.hit
        view.onDown = self.onDown
        view.onDrag = self.onDrag
        view.onUp = self.onUp
    }
}

private final class IconPressView: NSView {
    var hit: ((CGPoint) -> Bool)?
    var onDown: ((CGPoint) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onUp: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard self.hit?(self.overlayPoint(fromSuperview: point)) == true else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        self.onDown?(self.overlayPoint(inWindow: event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) {
        self.onDrag?(self.overlayPoint(inWindow: event.locationInWindow))
    }

    override func mouseUp(with event: NSEvent) {
        self.onUp?()
    }

    private func overlayPoint(fromSuperview point: NSPoint) -> CGPoint {
        let local = self.convert(point, from: self.superview)
        return self.overlayPoint(inView: local)
    }

    private func overlayPoint(inWindow point: NSPoint) -> CGPoint {
        let local = self.convert(point, from: nil)
        return self.overlayPoint(inView: local)
    }

    private func overlayPoint(inView local: NSPoint) -> CGPoint {
        if self.isFlipped {
            return CGPoint(x: local.x, y: local.y)
        }
        return CGPoint(x: local.x, y: self.bounds.height - local.y)
    }
}

private struct ScrollCatcher: NSViewRepresentable {
    var isEnabled: Bool
    var onEvent: (NSEvent) -> Bool

    func makeNSView(context: Context) -> ScrollCatcherView {
        let view = ScrollCatcherView()
        view.isEnabled = isEnabled
        view.onEvent = onEvent
        return view
    }

    func updateNSView(_ view: ScrollCatcherView, context: Context) {
        view.isEnabled = isEnabled
        view.onEvent = onEvent
    }
}

private final class ScrollCatcherView: NSView {
    var isEnabled = true
    var onEvent: ((NSEvent) -> Bool)?
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isEnabled, let onEvent = self.onEvent, onEvent(event) else {
                return event
            }
            return nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
