import XCTest
import GridBackCore

final class FolderMakeTests: XCTestCase {
    private func grid() -> LaunchGridLayout {
        LaunchGridLayout.make(overlayWidth: 1728, overlayHeight: 1117, columns: 7, rows: 5)
    }

    private func apps() -> [GridItem] {
        (0..<14).map { .app("a\($0)") }
    }

    private func sample(
        _ watch: inout FolderMakeWatch,
        now: TimeInterval,
        x: Double,
        y: Double,
        draggedID: String = "a0",
        draggedIsFolder: Bool = false,
        items: [GridItem]? = nil,
        hapticsEnabled: Bool = true
    ) -> FolderMakeResult {
        watch.sample(
            now: now,
            x: x,
            y: y,
            draggedID: draggedID,
            draggedIsFolder: draggedIsFolder,
            items: items ?? apps(),
            layout: grid(),
            hapticsEnabled: hapticsEnabled
        )
    }

    private func phase(_ result: FolderMakeResult) -> FolderDropPhase? {
        if case .holdTarget(_, let phase) = result.action { return phase }
        return nil
    }

    func testNamedTimingsStayAtTheApprovedValues() {
        XCTAssertEqual(FolderDrop.dwell, 0.5, accuracy: 0.000_001)
        XCTAssertEqual(FolderDrop.neighbourPause, 0.15, accuracy: 0.000_001)
        XCTAssertEqual(FolderDrop.reentryGrace, 0.18, accuracy: 0.000_001)
        XCTAssertEqual(FolderDrop.enterOutset, 8, accuracy: 0.000_001)
        XCTAssertEqual(FolderDrop.exitMargin, 20, accuracy: 0.000_001)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: nil), FolderDrop.dwell)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: "0.4"), 0.4)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: "0.5"), 0.5)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: "0.6"), 0.6)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: "0.45"), FolderDrop.dwell)
        XCTAssertEqual(FolderDrop.dwell(environmentValue: "fast"), FolderDrop.dwell)
    }

    func testDwellStartsOnTheIconAndNotOnTheLabel() {
        let layout = grid()
        let frame = try! XCTUnwrap(layout.iconPictureFrame(slot: 1))
        let labelX = frame.centerX
        let labelY = frame.centerY + frame.side / 2 + FolderDrop.enterOutset + 4
        XCTAssertFalse(frame.contains(labelX, labelY, outset: FolderDrop.enterOutset))
        XCTAssertEqual(layout.hitSlot(x: labelX, y: labelY), 1)
        XCTAssertTrue(frame.contains(frame.centerX, frame.centerY, outset: FolderDrop.enterOutset))

        var onLabel = FolderMakeWatch()
        let resting = sample(&onLabel, now: 0, x: labelX, y: labelY)
        XCTAssertEqual(resting.action, .keep)
        XCTAssertFalse(resting.fireHaptic)
        let stillOnLabel = sample(&onLabel, now: 2, x: labelX, y: labelY)
        XCTAssertEqual(stillOnLabel.action, .keep)
        XCTAssertNil(phase(stillOnLabel))

        var onIcon = FolderMakeWatch()
        let touched = sample(&onIcon, now: 0, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(touched.action, .holdTarget(id: "a1", phase: .touching))
        let ready = sample(&onIcon, now: FolderDrop.dwell, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(ready.action, .holdTarget(id: "a1", phase: .ready))
        XCTAssertTrue(ready.fireHaptic)
    }

    func testReentryWithinTheGraceKeepsDwellAndPastItStartsOver() {
        let frame = try! XCTUnwrap(grid().iconPictureFrame(slot: 1))
        let outsideX = frame.centerX + frame.side / 2 + FolderDrop.enterOutset + FolderDrop.exitMargin + 1

        var kept = FolderMakeWatch()
        _ = sample(&kept, now: 0, x: frame.centerX, y: frame.centerY)
        _ = sample(&kept, now: 0.40, x: frame.centerX, y: frame.centerY)
        _ = sample(&kept, now: 0.40, x: outsideX, y: frame.centerY)
        let returned = sample(&kept, now: 0.57, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(returned), .touching)
        let almost = sample(&kept, now: 0.66, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(almost), .touching)
        let ready = sample(&kept, now: 0.68, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(ready), .ready)

        var reset = FolderMakeWatch()
        _ = sample(&reset, now: 0, x: frame.centerX, y: frame.centerY)
        _ = sample(&reset, now: 0.40, x: frame.centerX, y: frame.centerY)
        _ = sample(&reset, now: 0.40, x: outsideX, y: frame.centerY)
        let late = sample(&reset, now: 0.59, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(late), .touching)
        let notYet = sample(&reset, now: 1.08, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(notYet), .touching)
    }

    func testLeavingBeyondTwentyPointsUnarmsAndTheMarginStaysArmed() {
        let frame = try! XCTUnwrap(grid().iconPictureFrame(slot: 1))
        let insideX = frame.centerX + frame.side / 2 + FolderDrop.enterOutset + 19
        let outsideX = frame.centerX + frame.side / 2 + FolderDrop.enterOutset + 21
        XCTAssertTrue(frame.contains(insideX, frame.centerY, outset: FolderDrop.enterOutset + FolderDrop.exitMargin))
        XCTAssertFalse(frame.contains(outsideX, frame.centerY, outset: FolderDrop.enterOutset + FolderDrop.exitMargin))
        XCTAssertFalse(frame.contains(insideX, frame.centerY, outset: FolderDrop.enterOutset))

        var watch = FolderMakeWatch()
        _ = sample(&watch, now: 0, x: frame.centerX, y: frame.centerY)
        let ready = sample(&watch, now: 0.5, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(ready), .ready)
        let margin = sample(&watch, now: 0.6, x: insideX, y: frame.centerY)
        XCTAssertEqual(margin.action, .holdTarget(id: "a1", phase: .ready))
        XCTAssertFalse(margin.fireHaptic)
        let left = sample(&watch, now: 0.7, x: outsideX, y: frame.centerY)
        XCTAssertNil(phase(left))
    }

    func testAShortGapDoesNotReorderAndALongerGapDoes() {
        let layout = grid()
        let left = try! XCTUnwrap(layout.iconPictureFrame(slot: 3))
        let right = try! XCTUnwrap(layout.iconPictureFrame(slot: 4))
        let gapX = (left.centerX + right.centerX) / 2
        let gapY = left.centerY
        XCTAssertNil(layout.hitSlot(x: gapX, y: gapY))
        XCTAssertFalse(left.contains(gapX, gapY, outset: FolderDrop.enterOutset + FolderDrop.exitMargin))
        XCTAssertFalse(right.contains(gapX, gapY, outset: FolderDrop.enterOutset + FolderDrop.exitMargin))
        let pages = [apps().map(\.id)]
        let original = Layout(pages: pages, metrics: GridMetrics(columns: 7, rows: 5))
        var session = GridReorderSession(appID: "a0", layout: original, page: 0)

        var watch = FolderMakeWatch()
        let entered = sample(&watch, now: 10, x: gapX, y: gapY)
        XCTAssertEqual(entered.action, .keep)
        apply(entered.action, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, original.orderedIDs)

        let brief = sample(&watch, now: 10.14, x: gapX, y: gapY)
        XCTAssertEqual(brief.action, .keep)
        apply(brief.action, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, original.orderedIDs)

        let held = sample(&watch, now: 10.15, x: gapX, y: gapY)
        guard case .reorder(let slot) = held.action else {
            return XCTFail("expected a reorder, got \(held.action)")
        }
        XCTAssertEqual(slot, layout.insertionSlot(x: gapX, y: gapY, itemCount: apps().count))
        apply(held.action, to: &session)
        XCTAssertNotEqual(session.preview.orderedIDs, original.orderedIDs)
    }

    func testCrossingAGapOntoTheNextIconDoesNotSlideWhenThePauseHasNotElapsed() {
        let layout = grid()
        let from = try! XCTUnwrap(layout.iconPictureFrame(slot: 1))
        let toward = try! XCTUnwrap(layout.iconPictureFrame(slot: 2))
        let gapX = (from.centerX + toward.centerX) / 2
        XCTAssertFalse(from.contains(gapX, from.centerY, outset: FolderDrop.enterOutset + FolderDrop.exitMargin))
        let original = Layout(pages: [apps().map(\.id)], metrics: GridMetrics(columns: 7, rows: 5))
        var session = GridReorderSession(appID: "a0", layout: original, page: 0)
        var watch = FolderMakeWatch()

        let holding = sample(&watch, now: 0, x: from.centerX, y: from.centerY)
        XCTAssertEqual(phase(holding), .touching)
        let crossing = sample(&watch, now: 0.05, x: gapX, y: from.centerY)
        XCTAssertEqual(crossing.action, .keep)
        apply(crossing.action, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, original.orderedIDs)

        let arrived = sample(&watch, now: 0.12, x: toward.centerX, y: toward.centerY)
        XCTAssertEqual(arrived.action, .holdTarget(id: "a2", phase: .touching))
        apply(arrived.action, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, original.orderedIDs)
    }

    func testHapticFiresOncePerReadyAndTheToggleCanSilenceIt() {
        let frame = try! XCTUnwrap(grid().iconPictureFrame(slot: 1))
        let outsideX = frame.centerX + frame.side / 2 + FolderDrop.enterOutset + FolderDrop.exitMargin + 1
        var watch = FolderMakeWatch()
        _ = sample(&watch, now: 0, x: frame.centerX, y: frame.centerY)
        let first = sample(&watch, now: 0.5, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(first), .ready)
        XCTAssertTrue(first.fireHaptic)
        let held = sample(&watch, now: 0.7, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(held), .ready)
        XCTAssertFalse(held.fireHaptic)
        _ = sample(&watch, now: 0.7, x: outsideX, y: frame.centerY)
        let again = sample(&watch, now: 0.8, x: frame.centerX, y: frame.centerY)
        XCTAssertEqual(phase(again), .ready)
        XCTAssertTrue(again.fireHaptic)

        var quiet = FolderMakeWatch()
        _ = sample(&quiet, now: 0, x: frame.centerX, y: frame.centerY, hapticsEnabled: false)
        let silenced = sample(&quiet, now: 0.5, x: frame.centerX, y: frame.centerY, hapticsEnabled: false)
        XCTAssertEqual(phase(silenced), .ready)
        XCTAssertFalse(silenced.fireHaptic)
        let stillQuiet = sample(&quiet, now: 0.8, x: frame.centerX, y: frame.centerY, hapticsEnabled: true)
        XCTAssertEqual(phase(stillQuiet), .ready)
        XCTAssertFalse(stillQuiet.fireHaptic)
    }

    func testAnExistingFolderTargetUsesTheSameReadyPhase() {
        var items = apps()
        items[4] = .folder("folder")
        let frame = try! XCTUnwrap(grid().iconPictureFrame(slot: 4))
        var watch = FolderMakeWatch()
        let touched = sample(&watch, now: 0, x: frame.centerX, y: frame.centerY, items: items)
        XCTAssertEqual(touched.action, .holdTarget(id: "folder", phase: .touching))
        let ready = sample(&watch, now: 0.5, x: frame.centerX, y: frame.centerY, items: items)
        XCTAssertEqual(ready.action, .holdTarget(id: "folder", phase: .ready))
    }

    func testDraggingAFolderAcrossAShortGapDoesNotReorder() {
        let layout = grid()
        let left = try! XCTUnwrap(layout.iconPictureFrame(slot: 3))
        let right = try! XCTUnwrap(layout.iconPictureFrame(slot: 4))
        let gapX = (left.centerX + right.centerX) / 2
        var items = apps()
        items[0] = .folder("folder")
        let original = Layout(pages: [items], metrics: GridMetrics(columns: 7, rows: 5))
        var session = GridReorderSession(appID: "folder", layout: original, page: 0)
        var watch = FolderMakeWatch()
        let crossing = sample(
            &watch,
            now: 0,
            x: gapX,
            y: left.centerY,
            draggedID: "folder",
            draggedIsFolder: true,
            items: items
        )
        XCTAssertEqual(crossing.action, .keep)
        apply(crossing.action, to: &session)
        XCTAssertEqual(session.preview.orderedIDs, original.orderedIDs)
    }

    func testTheRowEndIconCanStillBecomeAFolderAfterNeighboursReflow() {
        let layout = grid()
        let columns = layout.columns
        let ids = (0..<(columns * 2)).map { "a\($0)" }
        let items = ids.map { GridItem.app($0) }
        let original = Layout(pages: [ids], metrics: GridMetrics(columns: columns, rows: layout.rows))
        var session = GridReorderSession(appID: "a2", layout: original, page: 0)
        var watch = FolderMakeWatch()

        // Lift an icon out of the first row and rest in a gap on the next row.
        // The row closes up, and another icon slides into the far-right slot.
        let secondRow = try! XCTUnwrap(layout.iconPictureFrame(slot: columns))
        let neighbour = try! XCTUnwrap(layout.iconPictureFrame(slot: columns + 1))
        let gapX = (secondRow.centerX + neighbour.centerX) / 2
        let gapY = secondRow.centerY
        XCTAssertNil(layout.hitSlot(x: gapX, y: gapY))
        let waiting = sample(&watch, now: 0, x: gapX, y: gapY, draggedID: "a2", items: items)
        XCTAssertEqual(waiting.action, .keep)
        let reflow = sample(&watch, now: 0.2, x: gapX, y: gapY, draggedID: "a2", items: items)
        apply(reflow.action, to: &session)

        let endSlot = columns - 1
        let endID = session.preview.pages[0][endSlot].id
        let leftID = session.preview.pages[0][0].id
        XCTAssertNotEqual(endID, "a2")
        XCTAssertNotEqual(endID, "a\(endSlot)", "Expected the far-right slot to be a different icon after the row closed up")
        let frame = try! XCTUnwrap(layout.iconPictureFrame(slot: endSlot))
        let page = session.preview.pages[0]

        let leftFrame = try! XCTUnwrap(layout.iconPictureFrame(slot: 0))
        let leftGapX = (leftFrame.centerX + layout.iconPictureFrame(slot: 1)!.centerX) / 2
        let leftApproach = sample(
            &watch,
            now: 0.21,
            x: leftGapX,
            y: leftFrame.centerY,
            draggedID: "a2",
            items: page
        )
        apply(leftApproach.action, to: &session)
        XCTAssertEqual(session.preview.pages[0][0].id, leftID)
        let leftAim = sample(
            &watch,
            now: 0.22,
            x: leftFrame.centerX,
            y: leftFrame.centerY,
            draggedID: "a2",
            items: session.preview.pages[0]
        )
        XCTAssertEqual(leftAim.action, .holdTarget(id: leftID, phase: .touching))

        // Approaching through the gap beside that icon must not push it off the row.
        let approachX = (layout.iconPictureFrame(slot: endSlot - 1)!.centerX + frame.centerX) / 2
        let approach = sample(
            &watch,
            now: 0.30,
            x: approachX,
            y: frame.centerY,
            draggedID: "a2",
            items: session.preview.pages[0]
        )
        apply(approach.action, to: &session)
        XCTAssertEqual(session.preview.pages[0][endSlot].id, endID)

        let aimed = sample(
            &watch,
            now: 0.32,
            x: frame.centerX,
            y: frame.centerY,
            draggedID: "a2",
            items: session.preview.pages[0]
        )
        XCTAssertEqual(aimed.action, .holdTarget(id: endID, phase: .touching))
        apply(aimed.action, to: &session)
        XCTAssertEqual(session.preview.pages[0][endSlot].id, endID)

        let ready = sample(
            &watch,
            now: 0.32 + FolderDrop.dwell,
            x: frame.centerX,
            y: frame.centerY,
            draggedID: "a2",
            items: session.preview.pages[0]
        )
        XCTAssertEqual(ready.action, .holdTarget(id: endID, phase: .ready))
    }

    func testInsertionAtTheEndOfARowStaysOnThatRow() {
        let layout = grid()
        let row = 0
        let y = layout.originY + layout.rowStride * (Double(row) + 0.5)
        let rightHalf = layout.originX + layout.columnStride * (Double(layout.columns) - 0.2)
        let itemCount = layout.columns * 2
        let slot = layout.insertionSlot(x: rightHalf, y: y, itemCount: itemCount)
        XCTAssertEqual(slot, layout.columns - 1)
        XCTAssertNotEqual(slot, layout.columns)

        let leftHalf = layout.originX + layout.columnStride * (Double(layout.columns) - 0.8)
        XCTAssertEqual(layout.insertionSlot(x: leftHalf, y: y, itemCount: itemCount), layout.columns - 1)

        let nextRow = layout.originY + layout.rowStride * 1.2
        let firstColumn = layout.originX + layout.columnStride * 0.2
        XCTAssertEqual(layout.insertionSlot(x: firstColumn, y: nextRow, itemCount: itemCount), layout.columns)
    }

    func testPlateMetricsAndHalo() {
        let touching = FolderPlate.metrics(phase: .touching, increaseContrast: false)
        XCTAssertEqual(touching.scale, 1.10, accuracy: 0.000_001)
        XCTAssertEqual(touching.fillOpacity, 0.10, accuracy: 0.000_001)
        XCTAssertEqual(touching.strokeOpacity, 0.35, accuracy: 0.000_001)
        XCTAssertEqual(touching.strokeWidth, 1, accuracy: 0.000_001)
        XCTAssertEqual(touching.cornerRadius(iconSide: 80), 80 * 1.10 * 0.22, accuracy: 0.000_001)

        let ready = FolderPlate.metrics(phase: .ready, increaseContrast: false)
        XCTAssertEqual(ready.scale, 1.24, accuracy: 0.000_001)
        XCTAssertEqual(ready.fillOpacity, 0.24, accuracy: 0.000_001)
        XCTAssertEqual(ready.strokeOpacity, 0.90, accuracy: 0.000_001)
        XCTAssertEqual(ready.strokeWidth, 2.5, accuracy: 0.000_001)
        XCTAssertEqual(ready.cornerFactor, 0.22, accuracy: 0.000_001)

        let strongTouch = FolderPlate.metrics(phase: .touching, increaseContrast: true)
        XCTAssertEqual(strongTouch.fillOpacity, 0.36, accuracy: 0.000_001)
        XCTAssertEqual(strongTouch.strokeOpacity, 0.60, accuracy: 0.000_001)
        XCTAssertEqual(strongTouch.strokeWidth, 1, accuracy: 0.000_001)
        XCTAssertEqual(strongTouch.scale, FolderPlate.touchingScale, accuracy: 0.000_001)

        let strongReady = FolderPlate.metrics(phase: .ready, increaseContrast: true)
        XCTAssertEqual(strongReady.fillOpacity, 0.36, accuracy: 0.000_001)
        XCTAssertEqual(strongReady.strokeOpacity, 1, accuracy: 0.000_001)
        XCTAssertEqual(strongReady.strokeWidth, 3, accuracy: 0.000_001)

        XCTAssertEqual(Ink.light.folderDropFill(phase: .touching, increaseContrast: false), .white(opacity: 0.10))
        XCTAssertEqual(Ink.light.folderDropStroke(phase: .ready, increaseContrast: false), .white(opacity: 0.90))
        XCTAssertEqual(Ink.dark.folderDropFill(phase: .ready, increaseContrast: true).opacity, 0.36, accuracy: 0.000_001)
        XCTAssertEqual(Ink.dark.folderDropStroke(phase: .touching, increaseContrast: true).opacity, Ink.light.folderDropStroke(phase: .touching, increaseContrast: true).opacity)
        XCTAssertEqual(FolderPlate.appearDuration, 0.20, accuracy: 0.000_001)
        XCTAssertEqual(FolderPlate.dismissDuration, 0.12, accuracy: 0.000_001)
        XCTAssertEqual(FolderPlate.reduceMotionDuration, 0.15, accuracy: 0.000_001)

        XCTAssertTrue(FolderPlate.showsHalo(ink: .light, backdropIsPicture: true))
        XCTAssertTrue(FolderPlate.showsHalo(ink: .dark, backdropIsPicture: false))
        XCTAssertFalse(FolderPlate.showsHalo(ink: .light, backdropIsPicture: false))
    }

    func testSpringOpenDropIntoAFolderShowsTheAppOnce() {
        let metrics = GridMetrics(columns: 7, rows: 5)
        let layout = Layout(pages: [["notes", "mail", "photos"]], metrics: metrics)
        let made = FolderEditing.group(layout: layout, draggedAppID: "mail", targetID: "notes")
        let folder = try! XCTUnwrap(made.folders.first)
        XCTAssertEqual(folder.appIDs, ["notes", "mail"])

        let whileHolding = FolderEditing.visibleCopies(
            savedAppIDs: folder.appIDs,
            pendingAppID: "photos",
            pendingIndex: 2,
            floatingAppID: "photos"
        )
        XCTAssertEqual(whileHolding.filter { $0 == "photos" }.count, 1)
        XCTAssertEqual(whileHolding.filter { $0 == "notes" }.count, 1)
        XCTAssertEqual(whileHolding.filter { $0 == "mail" }.count, 1)

        let dropped = FolderEditing.insertApp(layout: made, appID: "photos", folderID: folder.id, at: 2)
        let saved = try! XCTUnwrap(dropped.folder(folder.id)).appIDs
        XCTAssertEqual(saved.filter { $0 == "photos" }.count, 1)
        XCTAssertFalse(dropped.orderedIDs.filter { $0 == "photos" }.count > 1)
        let afterLettingGo = FolderEditing.visibleCopies(
            savedAppIDs: saved,
            pendingAppID: nil,
            pendingIndex: nil,
            floatingAppID: nil
        )
        XCTAssertEqual(afterLettingGo.filter { $0 == "photos" }.count, 1)
        XCTAssertEqual(afterLettingGo, saved)

        let again = FolderEditing.visibleCopies(
            savedAppIDs: saved,
            pendingAppID: "photos",
            pendingIndex: 0,
            floatingAppID: "photos"
        )
        XCTAssertEqual(again.filter { $0 == "photos" }.count, 1)
    }

    func testAnOutsideClickClosesAnOpenFolderAfterTheDragIsLetGo() {
        XCTAssertTrue(FolderOutsideClick.closesFolder(folderIsOpen: true, dragStillHeld: false))
        XCTAssertFalse(FolderOutsideClick.closesFolder(folderIsOpen: true, dragStillHeld: true))
        XCTAssertFalse(FolderOutsideClick.closesFolder(folderIsOpen: false, dragStillHeld: false))
    }

    func testAFolderDropDoesNotKeepASecondFloatingPicture() {
        XCTAssertFalse(FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: true,
            previewMatchesOrigin: true,
            reduceMotion: false
        ))
        XCTAssertFalse(FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: true,
            previewMatchesOrigin: true,
            reduceMotion: true
        ))
        XCTAssertFalse(FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: false,
            previewMatchesOrigin: true,
            reduceMotion: true
        ))
        XCTAssertTrue(FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: false,
            previewMatchesOrigin: true,
            reduceMotion: false
        ))
        XCTAssertFalse(FolderDropSettle.keepFloatingIcon(
            appIsInsideFolder: false,
            previewMatchesOrigin: false,
            reduceMotion: false
        ))
    }

    func testDraggedPictureCenterSitsAboveThePointer() {
        let point = DraggedIconPoint.pictureCenter(
            pointerX: 40,
            pointerY: 200,
            labelHeight: 16,
            labelGap: 3,
            scale: 1.12
        )
        XCTAssertEqual(point.x, 40, accuracy: 0.000_001)
        XCTAssertEqual(point.y, 200 - (16 + 3) / 2 * 1.12, accuracy: 0.000_001)
        XCTAssertLessThan(point.y, 200)
    }

    func testFolderHapticPreferenceDefaultsOnAndRoundTrips() throws {
        XCTAssertEqual(PersistedState.folderDropHapticKey, "folderDropHaptic")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-haptic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        let store = PersistenceStore(directoryURL: directory)
        let older = """
        {
          "layout" : {
            "metrics" : { "columns" : 7, "rows" : 5 },
            "pages" : [ ["a"] ]
          },
          "shortcut" : { "carbonModifiers" : 6144, "keyCode" : 5, "keyLabel" : "G" },
          "version" : 2
        }
        """
        try Data(older.utf8).write(to: store.stateURL)
        let migrated = try XCTUnwrap(store.load())
        XCTAssertTrue(migrated.folderDropHaptic)

        var off = migrated
        off.folderDropHaptic = false
        try store.save(off)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertFalse(loaded.folderDropHaptic)
        let data = try Data(contentsOf: store.stateURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json[PersistedState.folderDropHapticKey] as? Bool, false)
    }

    private func apply(_ action: FolderMakeAction, to session: inout GridReorderSession) {
        if case .reorder(let slot) = action {
            session.hover(slot: slot, edge: nil)
        }
    }
}
