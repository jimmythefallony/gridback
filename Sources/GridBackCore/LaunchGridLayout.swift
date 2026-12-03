import Foundation

/// Where the icon grid sits on the overlay, and which icon a point hits.
///
/// The grid stays centered. Gaps between icons are not part of an icon's hit
/// area, so moving the pointer through a gap does not highlight anything.
public struct LaunchGridLayout: Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    public var iconSide: Double
    public var labelHeight: Double
    public var iconLabelGap: Double
    public var hitWidth: Double
    public var columnStride: Double
    public var rowStride: Double
    public var originX: Double
    public var originY: Double
    /// Full screen width. Each page is this wide; `originX` is padding inside the page.
    public var pageWidth: Double
    public var gridWidth: Double
    public var gridHeight: Double
    public var topChrome: Double
    public var bottomChrome: Double
    /// Horizontal center of the area not reserved by the Dock or menu bar.
    public var contentCenterX: Double
    public var searchCenterY: Double
    public var pageControlCenterY: Double

    public var contentHeight: Double {
        iconSide + iconLabelGap + labelHeight
    }

    public static func make(
        overlayWidth: Double,
        overlayHeight: Double,
        columns: Int,
        rows: Int,
        reserve: ScreenReserve = .none
    ) -> LaunchGridLayout {
        let columns = max(columns, 1)
        let rows = max(rows, 1)
        let reservedTop = max(0, reserve.top)
        let reservedLeft = max(0, reserve.left)
        let reservedBottom = max(0, reserve.bottom)
        let reservedRight = max(0, reserve.right)
        // The 108pt chrome clears the search pill and the page controls.
        // A visible Dock or menu bar pushes that chrome out past the reserved edge.
        let topChrome = max(108, reservedTop + 80)
        let bottomChrome = max(108, reservedBottom + 80)
        let usableWidth = max(overlayWidth - reservedLeft - reservedRight, 1)
        // About 9% of the usable width on each side. The rest is the icon area,
        // and that padding lives inside each full-width page.
        let sideMargin = usableWidth * 0.09
        let gridWidth = max(usableWidth - sideMargin * 2, 1)
        let columnStride = gridWidth / Double(columns)
        var iconSide = min(112, max(64, columnStride * 0.58))
        var rowStride = max(iconSide + 40, min(168, columnStride * 0.92))
        let availableHeight = max(overlayHeight - topChrome - bottomChrome, 1)
        if rowStride * Double(rows) > availableHeight {
            rowStride = availableHeight / Double(rows)
            iconSide = min(iconSide, max(56, rowStride * 0.62))
        }
        let gridHeight = rowStride * Double(rows)
        let originX = reservedLeft + (usableWidth - gridWidth) / 2
        let originY = topChrome + max(0, (availableHeight - gridHeight) / 2)
        let hitWidth = min(columnStride - 16, iconSide + 36)
        let labelHeight = min(28, max(16, rowStride - iconSide - 6))
        return LaunchGridLayout(
            columns: columns,
            rows: rows,
            iconSide: iconSide,
            labelHeight: labelHeight,
            iconLabelGap: 3,
            hitWidth: max(iconSide, hitWidth),
            columnStride: columnStride,
            rowStride: rowStride,
            originX: originX,
            originY: originY,
            pageWidth: overlayWidth,
            gridWidth: gridWidth,
            gridHeight: gridHeight,
            topChrome: topChrome,
            bottomChrome: bottomChrome,
            contentCenterX: reservedLeft + usableWidth / 2,
            searchCenterY: max(58, reservedTop + 36),
            pageControlCenterY: overlayHeight - max(58, reservedBottom + 36)
        )
    }

    /// Slot under a point in overlay coordinates, or nil when the point is in a
    /// gap, a margin, or outside the icon and its label.
    public func hitSlot(x: Double, y: Double) -> Int? {
        let localX = x - originX
        let localY = y - originY
        guard localX >= 0, localY >= 0, localX < gridWidth, localY < gridHeight else { return nil }
        let column = min(Int(localX / columnStride), columns - 1)
        let row = min(Int(localY / rowStride), rows - 1)
        let cellX = localX - Double(column) * columnStride
        let cellY = localY - Double(row) * rowStride
        let contentWidth = min(hitWidth, columnStride)
        let contentHeight = min(self.contentHeight + 8, rowStride)
        let contentX = (columnStride - contentWidth) / 2
        let contentY = (rowStride - contentHeight) / 2
        guard cellX >= contentX, cellX <= contentX + contentWidth else { return nil }
        guard cellY >= contentY, cellY <= contentY + contentHeight else { return nil }
        return row * columns + column
    }

    /// Where a drag should insert when it is in a gap rather than on an icon.
    /// The index is clamped to `itemCount`, so it never points at a missing cell.
    public func insertionSlot(x: Double, y: Double, itemCount: Int) -> Int? {
        guard columnStride > 0, rowStride > 0, columns > 0, rows > 0 else { return nil }
        let localX = x - originX
        let localY = y - originY
        guard localY >= 0, localY < gridHeight else { return nil }
        guard localX >= 0, localX < gridWidth else { return nil }
        let row = min(max(Int(localY / rowStride), 0), rows - 1)
        let gap = Int((localX / columnStride).rounded())
        // The right half of the last column rounds to `columns`, which is the
        // first slot of the next row. Keep that point on this row's last icon.
        let clampedGap = min(max(gap, 0), columns - 1)
        return min(max(row * columns + clampedGap, 0), max(itemCount, 0))
    }

    /// The pointer is over the icon artwork, not the label or the gap around the cell.
    public func isOverIconCenter(x: Double, y: Double, slot: Int) -> Bool {
        guard slot >= 0, columns > 0 else { return false }
        let centerX = originX + columnCenter(slot)
        let centerY = originY + rowCenter(slot) - (labelHeight + iconLabelGap) / 2
        let dx = x - centerX
        let dy = y - centerY
        let radius = iconSide * 0.5
        return dx * dx + dy * dy <= radius * radius
    }

    /// The icon artwork, not the label under it. `slot` must sit on this grid.
    public func iconPictureFrame(slot: Int) -> IconPictureFrame? {
        guard slot >= 0, columns > 0, rows > 0, slot < columns * rows else { return nil }
        return IconPictureFrame(
            centerX: originX + columnCenter(slot),
            centerY: originY + rowCenter(slot) - (labelHeight + iconLabelGap) / 2,
            side: iconSide
        )
    }

    public func columnCenter(_ slot: Int) -> Double {
        let column = slot % columns
        return (Double(column) + 0.5) * columnStride
    }

    public func rowCenter(_ slot: Int) -> Double {
        let row = slot / columns
        return (Double(row) + 0.5) * rowStride
    }
}

/// The square picture of one icon, in overlay coordinates.
public struct IconPictureFrame: Equatable, Sendable {
    public var centerX: Double
    public var centerY: Double
    public var side: Double

    public init(centerX: Double, centerY: Double, side: Double) {
        self.centerX = centerX
        self.centerY = centerY
        self.side = side
    }

    /// `outset` grows the square on every side. The edge counts as inside.
    public func contains(_ x: Double, _ y: Double, outset: Double) -> Bool {
        let half = side / 2 + outset
        return abs(x - centerX) <= half && abs(y - centerY) <= half
    }
}

/// How neighboring icons slide when a drag changes their slots.
public enum GridReorderMotion {
    public static let displacedDuration: Double = 0.16
    /// The cancelled icon and the icons it displaced share this ease-out.
    public static let cancelDuration: Double = 0.22
}

/// How icons already in an open folder move when their order changes.
public enum FolderNeighborSlide: Equatable, Sendable {
    case still
    case easeInOut(Double)
    case easeOut(Double)

    /// A drag uses the grid's slide. Cancelling uses the same ease-out as the icon going home.
    public static func forDrag(reduceMotion: Bool, returningHome: Bool) -> FolderNeighborSlide {
        if reduceMotion {
            return .still
        }
        if returningHome {
            return .easeOut(GridReorderMotion.cancelDuration)
        }
        return .easeInOut(GridReorderMotion.displacedDuration)
    }
}

/// The Escape slide. The home icon stays hidden while the preview returns with the floating tile.
public struct DragReturn: Equatable, Sendable {
    public var heldID: String
    /// The original order is part of this step, so it can move with the floating tile.
    public var previewRestored: Bool
    public var floating: Bool

    public var homeHidden: Bool { floating }

    public static func start(heldID: String) -> DragReturn {
        DragReturn(heldID: heldID, previewRestored: true, floating: true)
    }

    /// The slide has finished. Show the real icon and remove the floating tile together.
    public func finished() -> DragReturn {
        DragReturn(heldID: heldID, previewRestored: previewRestored, floating: false)
    }
}
