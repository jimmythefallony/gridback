import XCTest
import GridBackCore

final class FolderTests: XCTestCase {
    private let twoByTwo = GridMetrics(columns: 2, rows: 2)

    func testVersionOneLayoutStillLoads() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-folder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = PersistenceStore(directoryURL: directory)
        let body = """
        {
          "layout" : {
            "metrics" : { "columns" : 2, "rows" : 2 },
            "pages" : [ ["a", "b"], ["c"] ]
          },
          "shortcut" : { "carbonModifiers" : 6144, "keyCode" : 5, "keyLabel" : "G" },
          "version" : 1
        }
        """
        try Data(body.utf8).write(to: store.stateURL)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.version, 2)
        XCTAssertEqual(loaded.askedLocations, [])
        XCTAssertEqual(loaded.layout.orderedIDs, ["a", "b", "c"])
        XCTAssertTrue(loaded.layout.folders.isEmpty)
    }

    func testGroupingCreatesAFolderAndDoesNotDuplicateTheApps() {
        let layout = Layout(pages: [["a", "b", "c"]], metrics: twoByTwo)
        let grouped = FolderEditing.group(layout: layout, draggedAppID: "c", targetID: "a")
        XCTAssertEqual(grouped.folders.count, 1)
        XCTAssertEqual(grouped.folders[0].appIDs, ["a", "c"])
        XCTAssertEqual(grouped.orderedIDs.filter { $0 == "a" }.count, 1)
        XCTAssertEqual(grouped.orderedIDs.filter { $0 == "c" }.count, 1)
        XCTAssertEqual(grouped.orderedIDs, ["a", "c", "b"])
        XCTAssertEqual(grouped.pages[0].count, 2)
    }

    func testAddingToAnExistingFolderAndRemovingTheLastAppDeletesTheFolder() {
        let created = FolderEditing.group(
            layout: Layout(pages: [["a", "b", "c"]], metrics: twoByTwo),
            draggedAppID: "b",
            targetID: "a"
        )
        let folderID = created.pages[0][0].id
        let added = FolderEditing.group(layout: created, draggedAppID: "c", targetID: folderID)
        XCTAssertEqual(added.folders.count, 1)
        XCTAssertEqual(added.folders[0].appIDs, ["a", "b", "c"])
        XCTAssertEqual(Set(added.orderedIDs), ["a", "b", "c"])

        var taken = added
        for id in ["a", "b", "c"] {
            taken = FolderEditing.moveAppOut(layout: taken, appID: id, toPage: 0, toSlot: taken.pages.first?.count ?? 0)
        }
        XCTAssertTrue(taken.folders.isEmpty)
        XCTAssertEqual(Set(taken.orderedIDs), ["a", "b", "c"])
        XCTAssertEqual(taken.orderedIDs.count, 3)
    }

    func testEnteringANeighborDoesNotMoveItUntilTheHoldFinishes() {
        let layout = Layout(pages: [["font", "image", "meter"]], metrics: GridMetrics(columns: 7, rows: 5))
        var session = GridReorderSession(appID: "font", layout: layout, page: 0)
        let items = session.preview.pages[0]
        let entered = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: items,
            slot: 1,
            overIconCenter: true,
            dwellSeconds: 0
        )
        XCTAssertEqual(entered, .hold(targetID: "image", armed: false))
        apply(entered, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, ["font", "image", "meter"])

        let still = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: session.preview.pages[0],
            slot: 1,
            overIconCenter: true,
            dwellSeconds: 0.49
        )
        XCTAssertEqual(still, .hold(targetID: "image", armed: false))
        apply(still, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, ["font", "image", "meter"])

        let armed = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: session.preview.pages[0],
            slot: 1,
            overIconCenter: true,
            dwellSeconds: 0.5
        )
        XCTAssertEqual(armed, .hold(targetID: "image", armed: true))
        apply(armed, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, ["font", "image", "meter"])
    }

    func testLeavingTheIconBeforeTheHoldReordersInTheGap() {
        let layout = Layout(pages: [["font", "image", "meter"]], metrics: GridMetrics(columns: 7, rows: 5))
        var session = GridReorderSession(appID: "font", layout: layout, page: 0)
        let cancelled = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: session.preview.pages[0],
            slot: 1,
            overIconCenter: true,
            dwellSeconds: 0.2
        )
        XCTAssertEqual(cancelled, .hold(targetID: "image", armed: false))
        apply(cancelled, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, ["font", "image", "meter"])

        let gap = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: session.preview.pages[0],
            slot: nil,
            overIconCenter: false,
            dwellSeconds: 0
        )
        XCTAssertEqual(gap, .reorder(slot: nil))
        apply(.reorder(slot: 3), to: &session)
        XCTAssertEqual(session.preview.orderedIDs, ["image", "meter", "font"])
    }

    func testDraggingAFolderStillReordersAndDoesNotNest() {
        let layout = Layout(pages: [["font", "image"]], metrics: GridMetrics(columns: 7, rows: 5))
        let resolution = DragArbitration.resolve(
            draggedID: "folder.1",
            draggedIsFolder: true,
            items: [.folder("folder.1"), .app("image")],
            slot: 1,
            overIconCenter: true,
            dwellSeconds: 2
        )
        XCTAssertEqual(resolution, .reorder(slot: 1))
        XCTAssertEqual(
            FolderDrop.decision(draggedIsFolder: true, hoveredID: "image", pointerOverIconCenter: true, dwellSeconds: 2),
            .reorder
        )
        _ = layout
    }

    func testIconCenterOnARealGridStaysTheNeighborWhileTheGapDoesNot() {
        let grid = LaunchGridLayout.make(overlayWidth: 1728, overlayHeight: 1117, columns: 7, rows: 5)
        let imageSlot = 4
        let centerX = grid.originX + grid.columnCenter(imageSlot)
        let centerY = grid.originY + grid.rowCenter(imageSlot) - (grid.labelHeight + grid.iconLabelGap) / 2
        XCTAssertEqual(grid.hitSlot(x: centerX, y: centerY), imageSlot)
        XCTAssertTrue(grid.isOverIconCenter(x: centerX, y: centerY, slot: imageSlot))
        let items: [GridItem] = ["a", "b", "c", "font", "image", "meter"]
        let onIcon = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: items,
            slot: grid.hitSlot(x: centerX, y: centerY),
            overIconCenter: true,
            dwellSeconds: 0
        )
        XCTAssertEqual(onIcon, .hold(targetID: "image", armed: false))

        let gapX = grid.originX + grid.columnStride * 4
        XCTAssertNil(grid.hitSlot(x: gapX, y: centerY))
        let gap = DragArbitration.resolve(
            draggedID: "font",
            draggedIsFolder: false,
            items: items,
            slot: nil,
            overIconCenter: false,
            dwellSeconds: 0
        )
        XCTAssertEqual(gap, .reorder(slot: nil))
        XCTAssertNotNil(grid.insertionSlot(x: gapX, y: centerY, itemCount: items.count))
    }

    func testDraggingAFolderDoesNotNest() {
        XCTAssertEqual(
            FolderDrop.decision(draggedIsFolder: true, hoveredID: "a", pointerOverIconCenter: true, dwellSeconds: 2),
            .reorder
        )
        XCTAssertEqual(
            FolderDrop.decision(draggedIsFolder: false, hoveredID: "a", pointerOverIconCenter: true, dwellSeconds: 0.1),
            .reorder
        )
        XCTAssertEqual(
            FolderDrop.decision(draggedIsFolder: false, hoveredID: "a", pointerOverIconCenter: false, dwellSeconds: 2),
            .reorder
        )
        XCTAssertEqual(
            FolderDrop.decision(draggedIsFolder: false, hoveredID: "a", pointerOverIconCenter: true, dwellSeconds: 0.5),
            .combine(targetID: "a")
        )
    }

    private func apply(_ resolution: DragResolution, to session: inout GridReorderSession) {
        if case .reorder(let slot) = resolution {
            session.hover(slot: slot, edge: nil)
        }
    }

    func testRenameAndSearchOrderIncludeFolderApps() {
        let grouped = FolderEditing.group(
            layout: Layout(pages: [["notes", "mail"]], metrics: .classic),
            draggedAppID: "mail",
            targetID: "notes"
        )
        let renamed = FolderEditing.rename(layout: grouped, folderID: grouped.folders[0].id, name: "  Work  ")
        XCTAssertEqual(renamed.folders[0].name, "Work")
        XCTAssertEqual(renamed.orderedIDs, ["notes", "mail"])
        let apps = renamed.orderedIDs.map {
            AppRecord(bundleIdentifier: $0, bundlePath: "/Applications/\($0).app", displayName: $0 == "notes" ? "Notes" : "Mail")
        }
        XCTAssertEqual(SearchMatcher.filter(apps, query: "mai").map(\.id), ["mail"])
    }

    func testEscapeClosesTheFolderBeforeTheGrid() {
        XCTAssertEqual(
            SearchKeyRouting.action(keyCode: 53, characters: "", modifiers: [], isSearching: true, columns: 7, folderIsOpen: true),
            .clearSearch
        )
        XCTAssertEqual(
            SearchKeyRouting.action(keyCode: 53, characters: "", modifiers: [], isSearching: false, columns: 7, folderIsOpen: true),
            .closeFolder
        )
        XCTAssertEqual(
            SearchKeyRouting.action(keyCode: 53, characters: "", modifiers: [], isSearching: false, columns: 7, folderIsOpen: false),
            .dismiss
        )
    }

    func testFolderRoundTripKeepsNameAndOrder() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-folder-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = PersistenceStore(directoryURL: directory)
        let grouped = FolderEditing.group(
            layout: Layout(pages: [["a", "b", "c"]], metrics: twoByTwo),
            draggedAppID: "b",
            targetID: "a"
        )
        let named = FolderEditing.rename(layout: grouped, folderID: grouped.folders[0].id, name: "Tools")
        try store.save(PersistedState(layout: named, shortcut: .default))
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.layout.folders.map(\.name), ["Tools"])
        XCTAssertEqual(loaded.layout.folders.map(\.appIDs), [["a", "b"]])
    }

    func testOnlyANewFolderReportsAnIdentifierToOpen() {
        let layout = Layout(pages: [["a", "b", "c"]], metrics: twoByTwo)
        let created = FolderEditing.group(layout: layout, draggedAppID: "b", targetID: "a")
        XCTAssertEqual(FolderEditing.createdFolderID(before: layout, after: created), created.folders[0].id)
        let added = FolderEditing.group(layout: created, draggedAppID: "c", targetID: created.folders[0].id)
        XCTAssertNil(FolderEditing.createdFolderID(before: created, after: added))
    }

    func testFolderShapeWidensFromTheSquareTileAndKeepsSideMargins() {
        let wide = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 800,
            appCount: 2
        )
        XCTAssertEqual(wide.width, 700, accuracy: 0.001)
        XCTAssertEqual(wide.iconSide, 64, accuracy: 0.001)
        XCTAssertEqual(wide.columnStride, 100, accuracy: 0.001)
        XCTAssertEqual(wide.rows, 1)
        XCTAssertEqual(wide.height, 16 * 2 + 120, accuracy: 0.001)
        XCTAssertGreaterThan(wide.width, 460)
        XCTAssertEqual(wide.sideMargin, (1728 - 700) / 2, accuracy: 0.001)

        let twoRows = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 800,
            appCount: 8
        )
        XCTAssertEqual(twoRows.rows, 2)
        XCTAssertEqual(twoRows.height, wide.height + 120, accuracy: 0.001)
        XCTAssertEqual(twoRows.iconSide, wide.iconSide, accuracy: 0.001)

        let squeezed = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 300,
            appCount: 40
        )
        XCTAssertLessThanOrEqual(squeezed.height, 300)
        XCTAssertLessThan(squeezed.iconSide, 64)
        XCTAssertEqual(squeezed.rows, 6)

        let narrowOverlay = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 640,
            availableHeight: 800,
            appCount: 4
        )
        XCTAssertEqual(narrowOverlay.width, 608, accuracy: 0.001)
        XCTAssertEqual(narrowOverlay.sideMargin, 16, accuracy: 0.001)

        let tileSide = 80.0
        let closed = FolderPanelMetrics.shape(
            progress: 0,
            tileSide: tileSide,
            tileCenterX: 40,
            tileCenterY: 90,
            open: wide,
            openCenterX: 864,
            openCenterY: 500
        )
        XCTAssertEqual(closed.width, tileSide, accuracy: 0.001)
        XCTAssertEqual(closed.height, tileSide, accuracy: 0.001)
        XCTAssertEqual(closed.aspectRatio, 1, accuracy: 0.001)
        XCTAssertEqual(closed.centerX, 40, accuracy: 0.001)
        XCTAssertEqual(closed.centerY, 90, accuracy: 0.001)
        XCTAssertEqual(closed.cornerRadius, tileSide * FolderPanelMetrics.tileCornerFactor, accuracy: 0.001)

        let opened = FolderPanelMetrics.shape(
            progress: 1.4,
            tileSide: tileSide,
            tileCenterX: 40,
            tileCenterY: 90,
            open: wide,
            openCenterX: 864,
            openCenterY: 500
        )
        XCTAssertEqual(opened.width, wide.width, accuracy: 0.001)
        XCTAssertEqual(opened.height, wide.height, accuracy: 0.001)
        XCTAssertEqual(opened.centerX, 864, accuracy: 0.001)
        XCTAssertEqual(opened.cornerRadius, FolderPanelMetrics.openCornerRadius, accuracy: 0.001)
        XCTAssertNotEqual(opened.aspectRatio, 1, accuracy: 0.05)

        let mid = FolderPanelMetrics.shape(
            progress: 0.5,
            tileSide: tileSide,
            tileCenterX: 40,
            tileCenterY: 90,
            open: wide,
            openCenterX: 864,
            openCenterY: 500
        )
        XCTAssertEqual(mid.width, (tileSide + wide.width) / 2, accuracy: 0.001)
        XCTAssertEqual(mid.height, (tileSide + wide.height) / 2, accuracy: 0.001)
        XCTAssertNotEqual(mid.width / tileSide, mid.height / tileSide, accuracy: 0.05)
        XCTAssertNotEqual(mid.aspectRatio, opened.aspectRatio, accuracy: 0.05)
        XCTAssertNotEqual(mid.aspectRatio, 1, accuracy: 0.05)

        let iconStart = FolderPanelMetrics.iconBox(index: 0, appCount: 2, progress: 0, tileSide: tileSide, open: wide)
        let iconMid = FolderPanelMetrics.iconBox(index: 0, appCount: 2, progress: 0.5, tileSide: tileSide, open: wide)
        let iconEnd = FolderPanelMetrics.iconBox(index: 0, appCount: 2, progress: 1, tileSide: tileSide, open: wide)
        XCTAssertEqual(iconStart.side, tileSide / 3.6, accuracy: 0.001)
        XCTAssertEqual(iconEnd.side, wide.iconSide, accuracy: 0.001)
        XCTAssertEqual(iconMid.side, (iconStart.side + iconEnd.side) / 2, accuracy: 0.001)
        XCTAssertGreaterThan(iconEnd.side, iconStart.side)
    }

    func testLeavingThePanelRequiresTheHysteresisMargin() {
        let inside = FolderPanelExit.hasLeft(x: 200, y: 200, minX: 100, minY: 100, maxX: 300, maxY: 300)
        let barelyOutside = FolderPanelExit.hasLeft(x: 310, y: 200, minX: 100, minY: 100, maxX: 300, maxY: 300)
        let pastRight = FolderPanelExit.hasLeft(x: 325, y: 200, minX: 100, minY: 100, maxX: 300, maxY: 300)
        let pastTop = FolderPanelExit.hasLeft(x: 200, y: 70, minX: 100, minY: 100, maxX: 300, maxY: 300)
        XCTAssertFalse(inside)
        XCTAssertFalse(barelyOutside)
        XCTAssertTrue(pastRight)
        XCTAssertTrue(pastTop)
    }

    func testTheDropSlotChoosesTheGapAndACancelledDragDoesNotSave() throws {
        let created = FolderEditing.group(
            layout: Layout(pages: [["a", "b", "c"]], metrics: twoByTwo),
            draggedAppID: "b",
            targetID: "a"
        )
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])
        let atFront = FolderEditing.moveAppOut(layout: created, appID: "b", toPage: 0, toSlot: 0)
        let atEnd = FolderEditing.moveAppOut(layout: created, appID: "b", toPage: 0, toSlot: 2)
        XCTAssertEqual(atFront.pages[0].map(\.id).first, "b")
        XCTAssertEqual(atEnd.pages[0].map(\.id).last, "b")
        XCTAssertNotEqual(atFront.orderedIDs, atEnd.orderedIDs)
        XCTAssertFalse(atFront.folders[0].appIDs.contains("b"))
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-folder-drop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = PersistenceStore(directoryURL: directory)
        try store.save(PersistedState(layout: atEnd, shortcut: .default))
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.layout.orderedIDs, atEnd.orderedIDs)
        XCTAssertEqual(loaded.layout.folders[0].appIDs, ["a"])
        XCTAssertEqual(loaded.layout.pages[0].map(\.id).last, "b")
    }

    func testHoldingOpenCancelsWhenTheTargetChanges() {
        var watch = FolderHoldOpen.Watch()
        XCTAssertEqual(FolderHoldOpen.duration, 1)
        XCTAssertEqual(watch.sample(now: 0, targetID: "folder.a", targetIsExistingFolder: true), .waiting(targetID: "folder.a", elapsed: 0))
        XCTAssertEqual(
            watch.sample(now: 0.5, targetID: "folder.a", targetIsExistingFolder: true),
            .waiting(targetID: "folder.a", elapsed: 0.5)
        )
        XCTAssertEqual(
            watch.sample(now: 0.5, targetID: "folder.b", targetIsExistingFolder: true),
            .waiting(targetID: "folder.b", elapsed: 0)
        )
        if case .open(let id) = watch.sample(now: 1, targetID: "folder.b", targetIsExistingFolder: true) {
            XCTFail("opened \(id) before the new folder had been held for one second")
        }
        XCTAssertEqual(watch.sample(now: 1, targetID: nil, targetIsExistingFolder: false), .cancelled)
        XCTAssertEqual(
            watch.sample(now: 2, targetID: "folder.a", targetIsExistingFolder: true),
            .waiting(targetID: "folder.a", elapsed: 0)
        )
        XCTAssertEqual(
            watch.sample(now: 3, targetID: "folder.a", targetIsExistingFolder: true),
            .open(targetID: "folder.a")
        )
        XCTAssertEqual(
            watch.sample(now: 4, targetID: "folder.a", targetIsExistingFolder: true),
            .waiting(targetID: "folder.a", elapsed: 2)
        )
        XCTAssertEqual(watch.sample(now: 3, targetID: "app", targetIsExistingFolder: false), .cancelled)
    }

    func testChosenFolderInsertionReordersAndACancelDoesNotSave() {
        let created = FolderEditing.group(
            layout: Layout(pages: [["a", "b", "c", "d"]], metrics: twoByTwo),
            draggedAppID: "b",
            targetID: "a"
        )
        let folderID = created.folders[0].id
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])
        XCTAssertEqual(FolderEditing.previewOrder(existing: ["a", "b"], appID: "d", index: 0), ["d", "a", "b"])
        XCTAssertEqual(FolderEditing.previewOrder(existing: ["a", "b"], appID: "d", index: 1), ["a", "d", "b"])
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])

        let atFront = FolderEditing.insertApp(layout: created, appID: "d", folderID: folderID, at: 0)
        let atEnd = FolderEditing.insertApp(layout: created, appID: "d", folderID: folderID, at: 9)
        XCTAssertEqual(atFront.folders[0].appIDs, ["d", "a", "b"])
        XCTAssertEqual(atEnd.folders[0].appIDs, ["a", "b", "d"])
        XCTAssertEqual(atFront.orderedIDs.filter { $0 == "d" }.count, 1)
        XCTAssertFalse(atFront.pages.flatMap { $0.map(\.id) }.contains("d"))
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])
        XCTAssertTrue(created.orderedIDs.contains("d"))

        let metrics = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 800,
            appCount: 4
        )
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 10, localY: 20, slotCount: 4, open: metrics), 0)
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 60, localY: 20, slotCount: 4, open: metrics), 1)
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 250, localY: 20, slotCount: 4, open: metrics), 3)
    }

    func testOutsideReleaseLetsTheNextBackgroundClickCloseTheFolder() {
        var gate = FolderClickGate()
        gate.beginHoverInsertion()
        XCTAssertFalse(gate.outsideClickClosesFolder)
        gate.endDrag()
        XCTAssertTrue(gate.outsideClickClosesFolder)
        gate.endDrag()
        XCTAssertTrue(gate.outsideClickClosesFolder)
    }

    func testFolderNeighborsUseTheSameSlideDurationAsTheGrid() {
        XCTAssertEqual(GridReorderMotion.displacedDuration, 0.16, accuracy: 0.0001)
    }

    func testFolderNeighborsKeepSlidingDuringADragAndEaseHomeOnCancel() {
        XCTAssertEqual(
            FolderNeighborSlide.forDrag(reduceMotion: false, returningHome: false),
            .easeInOut(GridReorderMotion.displacedDuration)
        )
        XCTAssertEqual(
            FolderNeighborSlide.forDrag(reduceMotion: false, returningHome: true),
            .easeOut(GridReorderMotion.cancelDuration)
        )
        XCTAssertEqual(FolderNeighborSlide.forDrag(reduceMotion: true, returningHome: false), .still)
        XCTAssertEqual(GridReorderMotion.cancelDuration, 0.22, accuracy: 0.0001)
    }

    func testEscapeReturnHidesTheHomeIconUntilTheSlideFinishes() {
        let returning = DragReturn.start(heldID: "mail")
        XCTAssertTrue(returning.homeHidden)
        XCTAssertTrue(returning.previewRestored)
        XCTAssertTrue(returning.floating)
        let done = returning.finished()
        XCTAssertFalse(done.homeHidden)
        XCTAssertFalse(done.floating)
        XCTAssertTrue(done.previewRestored)
        XCTAssertEqual(done.heldID, "mail")
    }

    func testHoverOpenStaysUntilThePointerLeavesBothTheTileAndThePanel() {
        let tileMin = 360.0
        let tileMax = 440.0
        let panelMinX = 450.0
        let panelMaxX = 1150.0
        let panelMinY = 300.0
        let panelMaxY = 500.0
        let onTile = FolderInsertionGate.shouldClose(
            x: 400, y: 500,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY,
            anchorMinX: tileMin, anchorMinY: 460, anchorMaxX: tileMax, anchorMaxY: 540
        )
        let inPanel = FolderInsertionGate.shouldClose(
            x: 800, y: 400,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY,
            anchorMinX: tileMin, anchorMinY: 460, anchorMaxX: tileMax, anchorMaxY: 540
        )
        let beforeFrame = FolderInsertionGate.shouldClose(
            x: 200, y: 500,
            panelReady: false,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY,
            anchorMinX: tileMin, anchorMinY: 460, anchorMaxX: tileMax, anchorMaxY: 540
        )
        let leftBoth = FolderInsertionGate.shouldClose(
            x: 200, y: 500,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY,
            anchorMinX: tileMin, anchorMinY: 460, anchorMaxX: tileMax, anchorMaxY: 540
        )
        XCTAssertFalse(onTile)
        XCTAssertFalse(inPanel)
        XCTAssertFalse(beforeFrame)
        XCTAssertTrue(leftBoth)

        let belowPanelOnTile = FolderInsertionGate.isInsideContent(
            x: 400, y: 520,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY
        )
        let insidePanel = FolderInsertionGate.isInsideContent(
            x: 800, y: 400,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY
        )
        let marginOutside = FolderInsertionGate.isInsideContent(
            x: 800, y: 510,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY
        )
        XCTAssertFalse(belowPanelOnTile)
        XCTAssertTrue(insidePanel)
        XCTAssertFalse(marginOutside)
        XCTAssertFalse(FolderInsertionGate.shouldClose(
            x: 800, y: 510,
            panelReady: true,
            panelMinX: panelMinX, panelMinY: panelMinY, panelMaxX: panelMaxX, panelMaxY: panelMaxY,
            anchorMinX: tileMin, anchorMinY: 460, anchorMaxX: tileMax, anchorMaxY: 540
        ))

        let created = FolderEditing.group(
            layout: Layout(pages: [["a", "b", "c", "d"]], metrics: twoByTwo),
            draggedAppID: "b",
            targetID: "a"
        )
        let folderID = created.folders[0].id
        let stayed = created
        XCTAssertEqual(stayed.folders[0].appIDs, ["a", "b"])
        XCTAssertEqual(stayed.orderedIDs.filter { $0 == "d" }.count, 1)
        let dropped = FolderEditing.insertApp(layout: created, appID: "d", folderID: folderID, at: 1)
        XCTAssertEqual(dropped.folders[0].appIDs, ["a", "d", "b"])
        XCTAssertEqual(dropped.orderedIDs.filter { $0 == "d" }.count, 1)
        XCTAssertFalse(dropped.pages.flatMap { $0.map(\.id) }.contains("d"))

        var outside = HeldDrag()
        outside.beginGrid(appID: "d", origin: created)
        outside.beginInsertion(folderID: folderID, index: 1)
        outside.leaveInsertion()
        XCTAssertEqual(outside.resolveHoverRelease(insideContent: false), .reorder)
        XCTAssertEqual(outside.resolveHoverRelease(insideContent: true), .none)
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])

        var withdrawn = HeldDrag()
        withdrawn.beginGrid(appID: "d", origin: created)
        withdrawn.beginInsertion(folderID: folderID, index: 1)
        XCTAssertEqual(withdrawn.resolveHoverRelease(insideContent: false), .reorder)
        XCTAssertEqual(created.folders[0].appIDs, ["a", "b"])
        XCTAssertEqual(withdrawn.complete(), .none)

        var placed = HeldDrag()
        placed.beginGrid(appID: "d", origin: created)
        placed.beginInsertion(folderID: folderID, index: 1)
        XCTAssertEqual(placed.resolveHoverRelease(insideContent: true), .insert(appID: "d", folderID: folderID, index: 1))
        XCTAssertEqual(placed.complete(), .none)
    }

    func testEscapeCancelsTheDragBeforeItChangesTheFolderOrTheGrid() {
        let metrics = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 800,
            appCount: 2
        )
        let second = FolderPanelMetrics.iconBox(index: 1, appCount: 2, progress: 1, tileSide: 64, open: metrics)
        let first = FolderPanelMetrics.iconBox(index: 0, appCount: 2, progress: 1, tileSide: 64, open: metrics)
        XCTAssertEqual(
            FolderPanelMetrics.hitAppID(localX: second.centerX, localY: second.centerY, ids: ["voice", "dictionary"], tileSide: 64, open: metrics),
            "dictionary"
        )
        XCTAssertEqual(
            FolderPanelMetrics.hitAppID(localX: first.centerX, localY: first.centerY, ids: ["voice", "dictionary"], tileSide: 64, open: metrics),
            "voice"
        )
        XCTAssertNil(
            FolderPanelMetrics.hitAppID(localX: 0, localY: 0, ids: ["voice", "dictionary"], tileSide: 64, open: metrics)
        )

        let origin = FolderEditing.group(
            layout: Layout(pages: [["voice", "dictionary", "notes"]], metrics: twoByTwo),
            draggedAppID: "dictionary",
            targetID: "voice"
        )
        let folderID = origin.folders[0].id
        XCTAssertEqual(origin.folders[0].appIDs, ["voice", "dictionary"])

        func escape(_ drag: inout HeldDrag, folderIsOpen: Bool) -> OverlayCommand {
            OverlayCommanding.command(
                keyCode: 53,
                characters: "",
                modifiers: [],
                isSearching: false,
                folderIsOpen: folderIsOpen,
                columns: 2,
                drag: &drag
            )
        }

        var grid = HeldDrag()
        grid.beginGrid(appID: "notes", origin: origin)
        guard case .cancelDrag(let gridCancel) = escape(&grid, folderIsOpen: false) else {
            return XCTFail("grid drag did not cancel")
        }
        XCTAssertEqual(gridCancel.origin.folders[0].appIDs, ["voice", "dictionary"])
        XCTAssertFalse(gridCancel.closeTransientFolder)
        XCTAssertEqual(grid.complete(), .none)
        XCTAssertEqual(escape(&grid, folderIsOpen: false), .key(.dismiss))

        var inside = HeldDrag()
        inside.pickInsideFolder(appID: "dictionary", folderID: folderID, index: 1, origin: origin)
        XCTAssertEqual(inside.heldAppID, "dictionary")
        guard case .cancelDrag(let insideCancel) = escape(&inside, folderIsOpen: true) else {
            return XCTFail("folder drag did not cancel")
        }
        XCTAssertFalse(insideCancel.closeTransientFolder)
        XCTAssertEqual(insideCancel.origin.folders[0].appIDs, ["voice", "dictionary"])
        XCTAssertEqual(inside.complete(), .none)
        XCTAssertEqual(escape(&inside, folderIsOpen: true), .key(.closeFolder))

        var extracted = HeldDrag()
        extracted.pickInsideFolder(appID: "dictionary", folderID: folderID, index: 1, origin: origin)
        extracted.markExtracted()
        extracted.beginInsertion(folderID: folderID, index: 0)
        guard case .cancelDrag(let transition) = escape(&extracted, folderIsOpen: true) else {
            return XCTFail("extraction did not cancel")
        }
        XCTAssertTrue(transition.closeTransientFolder)
        XCTAssertEqual(transition.origin.orderedIDs.filter { $0 == "dictionary" }.count, 1)
        XCTAssertEqual(transition.origin.folders[0].appIDs, ["voice", "dictionary"])
        XCTAssertEqual(extracted.complete(), .none)

        var inserted = HeldDrag()
        inserted.beginGrid(appID: "notes", origin: origin)
        inserted.beginInsertion(folderID: folderID, index: 1)
        XCTAssertEqual(inserted.complete(), .insert(appID: "notes", folderID: folderID, index: 1))
        var dropped = HeldDrag()
        dropped.pickInsideFolder(appID: "dictionary", folderID: folderID, index: 1, origin: origin)
        dropped.markExtracted()
        XCTAssertEqual(dropped.heldAppID, "dictionary")
        XCTAssertEqual(dropped.complete(), .reorder)
    }

    func testClosedFolderDropAimsAtTheFolderTile() {
        let open = FolderPanelMetrics.openMetrics(
            gridWidth: 700,
            columns: 7,
            columnStride: 100,
            rowStride: 120,
            iconSide: 64,
            overlayWidth: 1728,
            availableHeight: 800,
            appCount: 5
        )
        let panelCenterX = 864.0
        let panelCenterY = 558.0
        let box = FolderPanelMetrics.iconBox(index: 4, appCount: 5, progress: 1, tileSide: 64, open: open)
        let slotX = panelCenterX - open.width / 2 + box.centerX
        let slotY = panelCenterY - open.height / 2 + box.centerY
        let tileX = 280.0
        let tileY = 360.0

        let closed = FolderDropFlight.choose(
            folderIsOpen: false,
            tileCenterX: tileX,
            tileCenterY: tileY,
            openSlotCenterX: slotX,
            openSlotCenterY: slotY
        )
        XCTAssertEqual(closed.centerX, tileX, accuracy: 0.001)
        XCTAssertEqual(closed.centerY, tileY, accuracy: 0.001)
        XCTAssertEqual(closed.scale, FolderDropFlight.closedScale, accuracy: 0.0001)
        XCTAssertGreaterThan(closed.scale, 0)
        XCTAssertLessThan(closed.scale, 1)
        XCTAssertEqual(closed.opacity, 0, accuracy: 0.001)
        XCTAssertEqual(FolderDropFlight.duration, 0.28, accuracy: 0.0001)
        XCTAssertGreaterThan(slotX, panelCenterX)
        XCTAssertNotEqual(closed.centerX, slotX)
        XCTAssertNotEqual(closed.centerY, slotY)

        let opened = FolderDropFlight.choose(
            folderIsOpen: true,
            tileCenterX: tileX,
            tileCenterY: tileY,
            openSlotCenterX: slotX,
            openSlotCenterY: slotY
        )
        XCTAssertEqual(opened.centerX, slotX, accuracy: 0.001)
        XCTAssertEqual(opened.centerY, slotY, accuracy: 0.001)
        XCTAssertEqual(opened.scale, 1, accuracy: 0.001)
        XCTAssertEqual(opened.opacity, 1, accuracy: 0.001)
    }

    func testMoveWithinFolderReordersAndLeavesUnknownIdsAlone() {
        let folder = AppFolder(id: "folder.kept", name: "Folder", appIDs: ["a", "b", "c"])
        let layout = Layout(pages: [[.folder(folder.id), .app("d")]], folders: [folder], metrics: twoByTwo)

        let toFront = FolderEditing.moveWithinFolder(layout: layout, appID: "c", folderID: folder.id, to: 0)
        XCTAssertEqual(toFront.folders[0].appIDs, ["c", "a", "b"])
        XCTAssertEqual(toFront.pages, layout.pages)
        XCTAssertEqual(FolderEditing.previewOrder(existing: folder.appIDs, appID: "c", index: 0), toFront.folders[0].appIDs)

        let toEnd = FolderEditing.moveWithinFolder(layout: layout, appID: "a", folderID: folder.id, to: 9)
        XCTAssertEqual(toEnd.folders[0].appIDs, ["b", "c", "a"])
        let negative = FolderEditing.moveWithinFolder(layout: layout, appID: "c", folderID: folder.id, to: -4)
        XCTAssertEqual(negative.folders[0].appIDs, ["c", "a", "b"])
        XCTAssertEqual(FolderEditing.moveWithinFolder(layout: layout, appID: "b", folderID: folder.id, to: 1), layout)
        XCTAssertEqual(FolderEditing.moveWithinFolder(layout: layout, appID: "missing", folderID: folder.id, to: 0), layout)
        XCTAssertEqual(FolderEditing.moveWithinFolder(layout: layout, appID: "a", folderID: "folder.missing", to: 0), layout)

        let other = AppFolder(id: "folder.other", name: "Folder", appIDs: ["z"])
        let two = Layout(pages: [[.folder(folder.id), .folder(other.id)]], folders: [folder, other], metrics: twoByTwo)
        XCTAssertEqual(FolderEditing.moveWithinFolder(layout: two, appID: "z", folderID: folder.id, to: 0), two)
    }

    func testInsideFolderDragKeepsItsIndexUntilEscape() {
        let origin = FolderEditing.group(
            layout: Layout(pages: [["voice", "dictionary", "notes"]], metrics: twoByTwo),
            draggedAppID: "dictionary",
            targetID: "voice"
        )
        let folderID = origin.folders[0].id
        var drag = HeldDrag()
        drag.pickInsideFolder(appID: "dictionary", folderID: folderID, index: 1, origin: origin)
        XCTAssertEqual(drag.heldAppID, "dictionary")
        drag.updateFolderIndex(0)
        XCTAssertEqual(drag.complete(), .moveInFolder(appID: "dictionary", folderID: folderID, index: 0))
        XCTAssertEqual(drag.complete(), .none)

        var cancelled = HeldDrag()
        cancelled.pickInsideFolder(appID: "dictionary", folderID: folderID, index: 1, origin: origin)
        cancelled.updateFolderIndex(0)
        guard case .cancelDrag(let cancellation) = OverlayCommanding.command(
            keyCode: 53,
            characters: "",
            modifiers: [],
            isSearching: false,
            folderIsOpen: true,
            columns: 2,
            drag: &cancelled
        ) else {
            return XCTFail("inside drag did not cancel")
        }
        XCTAssertFalse(cancellation.closeTransientFolder)
        XCTAssertEqual(cancellation.origin.folders[0].appIDs, ["voice", "dictionary"])
        XCTAssertEqual(cancelled.complete(), .none)
    }

    func testInsertionIndexCountsTheHeldApp() {
        let shared = (
            gridWidth: 700.0,
            columns: 7,
            columnStride: 100.0,
            rowStride: 120.0,
            iconSide: 64.0,
            overlayWidth: 1728.0,
            availableHeight: 800.0
        )
        let oneRow = FolderPanelMetrics.openMetrics(
            gridWidth: shared.gridWidth,
            columns: shared.columns,
            columnStride: shared.columnStride,
            rowStride: shared.rowStride,
            iconSide: shared.iconSide,
            overlayWidth: shared.overlayWidth,
            availableHeight: shared.availableHeight,
            appCount: 3
        )
        XCTAssertEqual(oneRow.rows, 1)
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 10, localY: 40, slotCount: 3, open: oneRow), 0)
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 1000, localY: 40, slotCount: 3, open: oneRow), 2)

        let twoRows = FolderPanelMetrics.openMetrics(
            gridWidth: shared.gridWidth,
            columns: shared.columns,
            columnStride: shared.columnStride,
            rowStride: shared.rowStride,
            iconSide: shared.iconSide,
            overlayWidth: shared.overlayWidth,
            availableHeight: shared.availableHeight,
            appCount: 10
        )
        XCTAssertEqual(twoRows.rows, 2)
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 10, localY: 40, slotCount: 10, open: twoRows), 0)
        let secondRow = FolderPanelMetrics.verticalPadding + twoRows.rowStride + 8
        XCTAssertEqual(FolderPanelMetrics.insertionIndex(localX: 10, localY: secondRow, slotCount: 10, open: twoRows), 7)
    }

    func testInsertAppCanReturnAnAppToTheSameFolder() {
        let folder = AppFolder(id: "folder.kept", name: "Folder", appIDs: ["a", "b", "c"])
        let layout = Layout(pages: [[.folder(folder.id), .app("d")]], folders: [folder], metrics: twoByTwo)
        let front = FolderEditing.insertApp(layout: layout, appID: "c", folderID: folder.id, at: 0)
        XCTAssertEqual(front.folders.map(\.id), [folder.id])
        XCTAssertEqual(front.folders[0].appIDs, ["c", "a", "b"])
        XCTAssertEqual(front.pages.first?.map(\.id), [folder.id, "d"])
        XCTAssertEqual(FolderEditing.insertApp(layout: layout, appID: "missing", folderID: folder.id, at: 0), layout)

        let only = AppFolder(id: "folder.only", name: "Folder", appIDs: ["a"])
        let single = Layout(pages: [[.folder(only.id)]], folders: [only], metrics: twoByTwo)
        let again = FolderEditing.insertApp(layout: single, appID: "a", folderID: only.id, at: 0)
        XCTAssertEqual(again.folders.map(\.id), [only.id])
        XCTAssertEqual(again.folders[0].appIDs, ["a"])
        XCTAssertEqual(again.pages.first?.map(\.id), [only.id])
    }

    func testAQuickDropDissolvesTheSourceFolderAndTheRemainingAppTakesItsSlot() {
        let folder = AppFolder(id: "folder.work", name: "Work", appIDs: ["a", "b"])
        let solo = AppFolder(id: "folder.solo", name: "Solo", appIDs: ["z"])
        let origin = Layout(
            pages: [[.app("c"), .folder(folder.id), .app("d"), .folder(solo.id)]],
            folders: [folder, solo],
            metrics: GridMetrics(columns: 7, rows: 5)
        )
        let preview = FolderEditing.moveAppOut(layout: origin, appID: "b", toPage: 0, toSlot: 0)
        XCTAssertEqual(preview.folder(folder.id)?.appIDs, ["a"])
        XCTAssertEqual(preview.pages[0].map(\.id), ["b", "c", folder.id, "d", solo.id])

        let folderSlot = preview.pages[0].firstIndex(of: .folder(folder.id))
        XCTAssertEqual(
            DragArbitration.resolve(
                draggedID: "b",
                draggedIsFolder: false,
                items: preview.pages[0],
                slot: folderSlot,
                overIconCenter: true,
                dwellSeconds: 0.49
            ),
            .hold(targetID: folder.id, armed: false)
        )

        var drag = HeldDrag()
        drag.pickInsideFolder(appID: "b", folderID: folder.id, index: 1, origin: origin)
        drag.markExtracted()
        let source = drag.sourceFolderID
        XCTAssertEqual(drag.complete(), .reorder)
        XCTAssertNil(drag.sourceFolderID)

        let dissolved = FolderEditing.dissolveSingleAppFolder(layout: preview, folderID: source ?? "")
        XCTAssertEqual(dissolved.revealedAppID, "a")
        XCTAssertEqual(dissolved.layout.pages[0].map(\.id), ["b", "c", "a", "d", solo.id])
        XCTAssertNil(dissolved.layout.folder(folder.id))
        XCTAssertFalse(dissolved.layout.folders.contains { $0.name == "Work" })
        XCTAssertEqual(dissolved.layout.folder(solo.id), solo)
        XCTAssertEqual(dissolved.layout.orderedIDs.filter { $0 == "a" }.count, 1)

        var gate = DragEscapeGate()
        XCTAssertEqual(
            gate.handle(
                keyCode: SearchKeyRouting.escapeKeyCode,
                modifiers: [],
                dragIsActive: false,
                folderIsOpen: dissolved.layout.folder(folder.id) != nil,
                isSearching: false,
                pointerIsDown: false
            ),
            .dismissGrid
        )
    }

    func testHoldingTheAppBackInsideTheSameFolderKeepsIt() {
        let folder = AppFolder(id: "folder.work", name: "Work", appIDs: ["a", "b"])
        let origin = Layout(
            pages: [[.folder(folder.id), .app("c")]],
            folders: [folder],
            metrics: twoByTwo
        )
        let preview = FolderEditing.moveAppOut(layout: origin, appID: "b", toPage: 0, toSlot: 1)
        XCTAssertEqual(preview.folder(folder.id)?.appIDs, ["a"])

        XCTAssertEqual(
            DragArbitration.resolve(
                draggedID: "b",
                draggedIsFolder: false,
                items: preview.pages[0],
                slot: preview.pages[0].firstIndex(of: .folder(folder.id)),
                overIconCenter: true,
                dwellSeconds: FolderDrop.dwell
            ),
            .hold(targetID: folder.id, armed: true)
        )
        let grouped = FolderEditing.group(layout: preview, draggedAppID: "b", targetID: folder.id)
        XCTAssertEqual(grouped.folder(folder.id)?.appIDs, ["a", "b"])
        XCTAssertEqual(grouped.folder(folder.id)?.name, "Work")
        let stayed = FolderEditing.dissolveSingleAppFolder(layout: grouped, folderID: folder.id)
        XCTAssertNil(stayed.revealedAppID)
        XCTAssertEqual(stayed.layout.folder(folder.id)?.appIDs, ["a", "b"])

        var drag = HeldDrag()
        drag.pickInsideFolder(appID: "b", folderID: folder.id, index: 1, origin: origin)
        drag.markExtracted()
        drag.beginInsertion(folderID: folder.id, index: 0)
        XCTAssertEqual(drag.sourceFolderID, folder.id)
        XCTAssertEqual(drag.complete(), .insert(appID: "b", folderID: folder.id, index: 0))
        let inserted = FolderEditing.insertApp(layout: origin, appID: "b", folderID: folder.id, at: 0)
        XCTAssertEqual(inserted.folder(folder.id)?.name, "Work")
        XCTAssertEqual(inserted.folder(folder.id)?.appIDs, ["b", "a"])
        XCTAssertEqual(inserted.pages[0].map(\.id), [folder.id, "c"])

        var left = HeldDrag()
        left.pickInsideFolder(appID: "b", folderID: folder.id, index: 1, origin: origin)
        left.markExtracted()
        left.beginInsertion(folderID: folder.id, index: 0)
        left.leaveInsertion()
        let source = left.sourceFolderID
        XCTAssertEqual(left.complete(), .reorder)
        let dissolved = FolderEditing.dissolveSingleAppFolder(layout: preview, folderID: source ?? "")
        XCTAssertEqual(dissolved.revealedAppID, "a")
        XCTAssertEqual(dissolved.layout.pages[0][0], .app("a"))
    }

    func testEscapeDuringADragOutRestoresTheFolder() {
        let folder = AppFolder(id: "folder.work", name: "Work", appIDs: ["a", "b"])
        let origin = Layout(
            pages: [[.folder(folder.id), .app("c")]],
            folders: [folder],
            metrics: twoByTwo
        )
        var drag = HeldDrag()
        drag.pickInsideFolder(appID: "b", folderID: folder.id, index: 1, origin: origin)
        drag.markExtracted()
        guard case .cancelDrag(let cancellation) = OverlayCommanding.command(
            keyCode: SearchKeyRouting.escapeKeyCode,
            characters: "",
            modifiers: [],
            isSearching: false,
            folderIsOpen: true,
            columns: 2,
            drag: &drag
        ) else {
            return XCTFail("dragging an app out did not cancel")
        }
        XCTAssertEqual(cancellation.origin, origin)
        XCTAssertEqual(drag.complete(), .none)
        XCTAssertNil(drag.sourceFolderID)
        XCTAssertNil(FolderEditing.dissolveSingleAppFolder(layout: cancellation.origin, folderID: folder.id).revealedAppID)
        XCTAssertEqual(
            OverlayCommanding.command(
                keyCode: SearchKeyRouting.escapeKeyCode,
                characters: "",
                modifiers: [],
                isSearching: false,
                folderIsOpen: true,
                columns: 2,
                drag: &drag
            ),
            .key(.closeFolder)
        )
    }

    func testALargerFolderAndASavedOneAppFolderStay() {
        let folder = AppFolder(id: "folder.work", name: "Work", appIDs: ["a", "b", "c"])
        let origin = Layout(pages: [[.folder(folder.id), .app("d")]], folders: [folder], metrics: twoByTwo)
        let preview = FolderEditing.moveAppOut(layout: origin, appID: "c", toPage: 0, toSlot: 2)
        let stayed = FolderEditing.dissolveSingleAppFolder(layout: preview, folderID: folder.id)
        XCTAssertNil(stayed.revealedAppID)
        XCTAssertEqual(stayed.layout, preview)
        XCTAssertEqual(stayed.layout.folder(folder.id)?.appIDs, ["a", "b"])
        XCTAssertEqual(stayed.layout.folder(folder.id)?.name, "Work")

        let solo = AppFolder(id: "folder.solo", name: "Solo", appIDs: ["z"])
        let saved = Layout(pages: [[.folder(solo.id), .app("c")]], folders: [solo], metrics: twoByTwo)
        XCTAssertEqual(LayoutEditor.repair(saved), saved)
        let merged = LayoutEditor.merge(
            existing: saved,
            discovered: [
                AppRecord(bundleIdentifier: "z", bundlePath: "/Applications/Z.app", displayName: "Z"),
                AppRecord(bundleIdentifier: "c", bundlePath: "/Applications/C.app", displayName: "C")
            ]
        )
        XCTAssertEqual(merged.folders, [solo])
        XCTAssertEqual(merged.pages, saved.pages)

        let only = AppFolder(id: "folder.only", name: "Only", appIDs: ["a"])
        let lone = Layout(pages: [[.folder(only.id), .app("b")]], folders: [only], metrics: twoByTwo)
        let emptied = FolderEditing.moveAppOut(layout: lone, appID: "a", toPage: 0, toSlot: 0)
        XCTAssertNil(emptied.folder(only.id))
        XCTAssertNil(FolderEditing.dissolveSingleAppFolder(layout: emptied, folderID: only.id).revealedAppID)
        var gate = DragEscapeGate()
        XCTAssertEqual(
            gate.handle(
                keyCode: SearchKeyRouting.escapeKeyCode,
                modifiers: [],
                dragIsActive: false,
                folderIsOpen: emptied.folder(only.id) != nil,
                isSearching: false,
                pointerIsDown: false
            ),
            .dismissGrid
        )
    }

    func testFolderMorphMatchesTheClosedTileAndTheOpenCard() {
        XCTAssertEqual(FolderMorph.duration, 0.28, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.titleDuration, 0.2, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.reduceMotionDuration, 0.15, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.openDuration(reduceMotion: false), 0.28, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.closeDuration(reduceMotion: false), 0.28, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.openDuration(reduceMotion: true), 0.15, accuracy: 0.000_001)
        XCTAssertEqual(FolderMorph.closeDuration(reduceMotion: true), 0.15, accuracy: 0.000_001)
        XCTAssertTrue(FolderMorph.morphsGeometry(reduceMotion: false))
        XCTAssertFalse(FolderMorph.morphsGeometry(reduceMotion: true))
        XCTAssertEqual(FolderPanelMetrics.tileCornerFactor, 0.22, accuracy: 0.000_001)
        XCTAssertEqual(FolderPanelMetrics.openCornerRadius, 28, accuracy: 0.000_001)
    }

    func testClickAndSpringLoadStartFromTheClosedTile() {
        for cause in [FolderMorph.Cause.click, FolderMorph.Cause.springLoad] {
            XCTAssertEqual(FolderMorph.startingProgress(cause: cause, reduceMotion: false), 0, accuracy: 0.000_001)
            XCTAssertEqual(FolderMorph.startingOpacity(reduceMotion: false), 1, accuracy: 0.000_001)
            XCTAssertEqual(FolderMorph.startingProgress(cause: cause, reduceMotion: true), 1, accuracy: 0.000_001)
            XCTAssertEqual(FolderMorph.startingOpacity(reduceMotion: true), 0, accuracy: 0.000_001)
        }
        XCTAssertEqual(
            FolderMorph.startingProgress(cause: .click, reduceMotion: false),
            FolderMorph.startingProgress(cause: .springLoad, reduceMotion: false)
        )
        XCTAssertEqual(
            FolderMorph.openDuration(reduceMotion: false),
            FolderDropFlight.duration,
            accuracy: 0.000_001
        )
    }
}
