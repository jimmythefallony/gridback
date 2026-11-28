import XCTest
import GridBackCore

final class IconPressTests: XCTestCase {
    func testClickWithoutMovementLaunches() {
        var press = IconPress()
        XCTAssertEqual(press.down(id: "notes", x: 10, y: 10), .none)
        XCTAssertEqual(press.move(x: 12, y: 11), .none)
        XCTAssertEqual(press.up(), .launch(id: "notes"))
        XCTAssertEqual(press.phase, .idle)
    }

    func testSmallWobbleStillLaunches() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.move(x: 8, y: 0), .none)
        XCTAssertEqual(press.up(), .launch(id: "notes"))
    }

    func testMovementPastTwelvePointsNeverLaunches() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.move(x: 13, y: 0), .beginDrag(id: "notes"))
        XCTAssertEqual(press.move(x: 20, y: 4), .move)
        XCTAssertEqual(press.up(), .commit)
        XCTAssertEqual(press.phase, .idle)
    }

    func testEscapeCancelsAndLaterPointerEventsDoNothing() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.move(x: 13, y: 0), .beginDrag(id: "notes"))
        XCTAssertEqual(press.escape(), .cancel)
        XCTAssertEqual(press.move(x: 40, y: 12), .none)
        XCTAssertEqual(press.up(), .none)
        XCTAssertEqual(press.escape(), .none)

        let origin = Layout(pages: [[.app("notes"), .app("mail")]], metrics: .classic)
        var drag = HeldDrag()
        drag.beginGrid(appID: "notes", origin: origin)
        let cancellation = drag.escape()
        XCTAssertEqual(cancellation?.origin.orderedIDs, ["notes", "mail"])
        XCTAssertEqual(drag.complete(), .none)

        XCTAssertEqual(press.down(id: "mail", x: 1, y: 1), .none)
        XCTAssertEqual(press.up(), .launch(id: "mail"))
    }

    func testAPressThatEscapesBeforeDraggingDoesNotLaunch() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.escape(), .cancel)
        XCTAssertEqual(press.up(), .none)
    }

    func testCancelSlideStartsAtTheLastPointAndEndsAtTheSlotCentre() {
        let grid = LaunchGridLayout.make(overlayWidth: 800, overlayHeight: 700, columns: 4, rows: 3)
        let slot = IconSlot.centre(slot: 0, grid: grid)
        let lastX = 410.0
        let lastY = 260.0
        let slide = IconSlide.cancel(lastX: lastX, lastY: lastY, slotCenterX: slot.x, slotCenterY: slot.y)
        XCTAssertEqual(slide.startX, lastX)
        XCTAssertEqual(slide.startY, lastY)
        XCTAssertEqual(slide.endX, slot.x)
        XCTAssertEqual(slide.endY, slot.y)
        XCTAssertNotEqual(slide.endX, lastX)
    }

    func testEscapeDuringAFolderDragDoesNotCloseTheFolder() {
        var gate = DragEscapeGate()
        XCTAssertEqual(
            gate.handle(keyCode: 53, modifiers: [], dragIsActive: true, folderIsOpen: true, isSearching: false, pointerIsDown: true),
            .cancelDrag
        )
        XCTAssertEqual(
            gate.handle(keyCode: 53, modifiers: [], dragIsActive: false, folderIsOpen: true, isSearching: false, pointerIsDown: true),
            .ignore
        )
        gate.pointerReleased()
        XCTAssertEqual(
            gate.handle(keyCode: 53, modifiers: [], dragIsActive: false, folderIsOpen: true, isSearching: false, pointerIsDown: false),
            .closeFolder
        )
    }

    func testEscapeWithNoDragStillClosesTheGrid() {
        var gate = DragEscapeGate()
        XCTAssertEqual(
            gate.handle(keyCode: 53, modifiers: [], dragIsActive: false, folderIsOpen: false, isSearching: false, pointerIsDown: false),
            .dismissGrid
        )
    }

    func testReturnLaunchesTheSelectedSearchResult() {
        let ids = ["notes", "mail", "maps"]
        let launched = SearchLaunch.id(
            keyCode: 36,
            characters: "\r",
            modifiers: [],
            isSearching: true,
            columns: 7,
            resultIDs: ids,
            selectedIndex: 1
        )
        XCTAssertEqual(launched, "mail")
    }
}
