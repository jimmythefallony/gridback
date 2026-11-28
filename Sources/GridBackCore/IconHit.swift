import Foundation

/// An icon under a point. Gaps, padding, and the area outside a folder card are not hits.
public enum IconHit: Equatable, Sendable {
    case grid(id: String)
    case folder(id: String)
}

/// The open folder card, in the same coordinates as the point passed to `iconHit`.
public struct FolderCardHit: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var ids: [String]
    public var tileSide: Double
    public var open: FolderOpenMetrics

    public init(minX: Double, minY: Double, ids: [String], tileSide: Double, open: FolderOpenMetrics) {
        self.minX = minX
        self.minY = minY
        self.ids = ids
        self.tileSide = tileSide
        self.open = open
    }
}

/// Pages of icons plus the grid geometry used to hit-test them.
public struct IconHitLayout: Equatable, Sendable {
    public var pages: [[GridItem]]
    public var grid: LaunchGridLayout

    public init(pages: [[GridItem]], grid: LaunchGridLayout) {
        self.pages = pages
        self.grid = grid
    }
}

public enum IconHitting {
    /// `pointX` is along the page strip: page 0 starts at 0 and each later page starts one `pageWidth` further on.
    /// A point inside an open folder card is tested there first. Outside that card, the grid is tested.
    public static func iconHit(
        pointX: Double,
        pointY: Double,
        page: Int,
        layout: IconHitLayout,
        folder: FolderCardHit?
    ) -> IconHit? {
        if let folder, let hit = folderHit(x: pointX, y: pointY, folder: folder) {
            return hit
        }
        if let folder, isInside(x: pointX, y: pointY, folder: folder) {
            return nil
        }
        let pageX = pointX - Double(page) * layout.grid.pageWidth
        guard let slot = layout.grid.hitSlot(x: pageX, y: pointY) else { return nil }
        guard layout.pages.indices.contains(page), slot < layout.pages[page].count else { return nil }
        return .grid(id: layout.pages[page][slot].id)
    }

    private static func isInside(x: Double, y: Double, folder: FolderCardHit) -> Bool {
        let localX = x - folder.minX
        let localY = y - folder.minY
        return localX >= 0 && localY >= 0 && localX <= folder.open.width && localY <= folder.open.height
    }

    private static func folderHit(x: Double, y: Double, folder: FolderCardHit) -> IconHit? {
        guard isInside(x: x, y: y, folder: folder) else { return nil }
        guard let id = FolderPanelMetrics.hitAppID(
            localX: x - folder.minX,
            localY: y - folder.minY,
            ids: folder.ids,
            tileSide: folder.tileSide,
            open: folder.open
        ) else { return nil }
        return .folder(id: id)
    }
}
