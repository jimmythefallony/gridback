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

    func testMovementPastTheThresholdNeverLaunches() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.move(x: 5, y: 0), .beginDrag(id: "notes"))
        XCTAssertEqual(press.move(x: 20, y: 4), .move)
        XCTAssertEqual(press.up(), .commit)
        XCTAssertEqual(press.phase, .idle)
    }

    func testEscapeCancelsAndLaterPointerEventsDoNothing() {
        var press = IconPress()
        press.down(id: "notes", x: 0, y: 0)
        XCTAssertEqual(press.move(x: 10, y: 0), .beginDrag(id: "notes"))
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
        XCTAssertNil(
            SearchLaunch.id(
                keyCode: 36,
                characters: "\r",
                modifiers: [],
                isSearching: false,
                columns: 7,
                resultIDs: ids,
                selectedIndex: 1
            )
        )
    }
}
