import XCTest
import GridBackCore

final class IconHitTests: XCTestCase {
    private let grid = LaunchGridLayout.make(overlayWidth: 800, overlayHeight: 700, columns: 4, rows: 3)

    func testIconCentreHits() {
        let layout = IconHitLayout(pages: [[.app("notes"), .app("mail")]], grid: grid)
        let point = iconCentre(slot: 0)
        XCTAssertEqual(IconHitting.iconHit(pointX: point.x, pointY: point.y, page: 0, layout: layout, folder: nil), .grid(id: "notes"))
    }

    func testGapsAndPaddingMiss() {
        let layout = IconHitLayout(pages: [[.app("notes")]], grid: grid)
        XCTAssertNil(IconHitting.iconHit(pointX: 0, pointY: 0, page: 0, layout: layout, folder: nil))
        let gap = gapBetweenFirstColumns()
        XCTAssertNil(IconHitting.iconHit(pointX: gap.x, pointY: gap.y, page: 0, layout: layout, folder: nil))
    }

    func testSecondPageUsesThePageOffset() {
        let layout = IconHitLayout(
            pages: [[.app("notes")], [.app("mail")]],
            grid: grid
        )
        let centre = iconCentre(slot: 0)
        let shifted = centre.x + grid.pageWidth
        XCTAssertNil(IconHitting.iconHit(pointX: shifted, pointY: centre.y, page: 0, layout: layout, folder: nil))
        XCTAssertEqual(
            IconHitting.iconHit(pointX: shifted, pointY: centre.y, page: 1, layout: layout, folder: nil),
            .grid(id: "mail")
        )
    }

    func testOpenFolderCardHitsTheAppInside() {
        let open = FolderPanelMetrics.openMetrics(
            gridWidth: grid.gridWidth,
            columns: 4,
            columnStride: grid.columnStride,
            rowStride: grid.rowStride,
            iconSide: grid.iconSide,
            overlayWidth: grid.pageWidth,
            availableHeight: grid.gridHeight,
            appCount: 2
        )
        let card = FolderCardHit(minX: 40, minY: 80, ids: ["notes", "mail"], tileSide: grid.iconSide, open: open)
        let box = FolderPanelMetrics.iconBox(index: 0, appCount: 2, progress: 1, tileSide: grid.iconSide, open: open)
        let hit = IconHitting.iconHit(
            pointX: card.minX + box.centerX,
            pointY: card.minY + box.centerY,
            page: 0,
            layout: IconHitLayout(pages: [[.app("calendar")]], grid: grid),
            folder: card
        )
        XCTAssertEqual(hit, .folder(id: "notes"))
    }

    func testPointsOutsideTheFolderCardMissIt() {
        let open = FolderPanelMetrics.openMetrics(
            gridWidth: grid.gridWidth,
            columns: 4,
            columnStride: grid.columnStride,
            rowStride: grid.rowStride,
            iconSide: grid.iconSide,
            overlayWidth: grid.pageWidth,
            availableHeight: grid.gridHeight,
            appCount: 1
        )
        let card = FolderCardHit(minX: 200, minY: 200, ids: ["notes"], tileSide: grid.iconSide, open: open)
        let outside = IconHitting.iconHit(
            pointX: card.minX - 8,
            pointY: card.minY - 8,
            page: 0,
            layout: IconHitLayout(pages: [[.app("mail")]], grid: grid),
            folder: card
        )
        XCTAssertNil(outside)
    }

    func testGridIconsJustOutsideAnOpenFolderAreNotHits() {
        let layout = IconHitLayout(pages: [[.app("mail"), .folder("projects")]], grid: grid)
        let app = iconCentre(slot: 0)
        let folderIcon = iconCentre(slot: 1)
        XCTAssertEqual(
            IconHitting.iconHit(pointX: app.x, pointY: app.y, page: 0, layout: layout, folder: nil),
            .grid(id: "mail")
        )
        XCTAssertEqual(
            IconHitting.iconHit(pointX: folderIcon.x, pointY: folderIcon.y, page: 0, layout: layout, folder: nil),
            .grid(id: "projects")
        )
        let open = folderCard(minX: folderIcon.x + 8, minY: folderIcon.y + 8)
        XCTAssertNil(IconHitting.iconHit(pointX: app.x, pointY: app.y, page: 0, layout: layout, folder: open))
        XCTAssertNil(IconHitting.iconHit(pointX: folderIcon.x, pointY: folderIcon.y, page: 0, layout: layout, folder: open))
    }

    func testGridIconsJustOutsideAClosingFolderAreNotHits() {
        let layout = IconHitLayout(pages: [[.app("mail"), .folder("projects")]], grid: grid)
        let app = iconCentre(slot: 0)
        let folderIcon = iconCentre(slot: 1)
        let closing = folderCard(minX: folderIcon.x + 8, minY: folderIcon.y + 8)
        XCTAssertNil(IconHitting.iconHit(pointX: app.x, pointY: app.y, page: 0, layout: layout, folder: closing))
        XCTAssertNil(IconHitting.iconHit(pointX: folderIcon.x, pointY: folderIcon.y, page: 0, layout: layout, folder: closing))
    }

    private func folderCard(minX: Double, minY: Double) -> FolderCardHit {
        let open = FolderPanelMetrics.openMetrics(
            gridWidth: grid.gridWidth,
            columns: 4,
            columnStride: grid.columnStride,
            rowStride: grid.rowStride,
            iconSide: grid.iconSide,
            overlayWidth: grid.pageWidth,
            availableHeight: grid.gridHeight,
            appCount: 1
        )
        return FolderCardHit(minX: minX, minY: minY, ids: ["notes"], tileSide: grid.iconSide, open: open)
    }

    private func iconCentre(slot: Int) -> (x: Double, y: Double) {
        let lift = (grid.labelHeight + grid.iconLabelGap) / 2
        return (
            grid.originX + grid.columnCenter(slot),
            grid.originY + grid.rowCenter(slot) - lift
        )
    }

    private func gapBetweenFirstColumns() -> (x: Double, y: Double) {
        let contentWidth = min(grid.hitWidth, grid.columnStride)
        let contentX = (grid.columnStride - contentWidth) / 2
        return (grid.originX + contentX - 2, iconCentre(slot: 0).y)
    }
}
