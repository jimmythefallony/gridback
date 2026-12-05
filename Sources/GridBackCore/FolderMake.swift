import Foundation

/// What letting go would do while an app is held over another icon.
public enum FolderDropPhase: Equatable, Sendable {
    /// Over the icon. Letting go only reorders.
    case touching
    /// The hold has finished. Letting go makes a folder or adds to one.
    case ready
}

/// One sample of a folder drag. `keep` leaves the other icons where they are.
public enum FolderMakeAction: Equatable, Sendable {
    case keep
    case reorder(slot: Int?)
    case holdTarget(id: String, phase: FolderDropPhase)
}

public struct FolderMakeResult: Equatable, Sendable {
    public var action: FolderMakeAction
    public var fireHaptic: Bool

    public init(action: FolderMakeAction, fireHaptic: Bool) {
        self.action = action
        self.fireHaptic = fireHaptic
    }
}

/// The folder plate drawn behind an icon while a drop is aimed at it.
public struct FolderPlateMetrics: Equatable, Sendable {
    public var scale: Double
    public var fillOpacity: Double
    public var strokeOpacity: Double
    public var strokeWidth: Double
    public var cornerFactor: Double

    public init(
        scale: Double,
        fillOpacity: Double,
        strokeOpacity: Double,
        strokeWidth: Double,
        cornerFactor: Double
    ) {
        self.scale = scale
        self.fillOpacity = fillOpacity
        self.strokeOpacity = strokeOpacity
        self.strokeWidth = strokeWidth
        self.cornerFactor = cornerFactor
    }

    public func side(iconSide: Double) -> Double {
        iconSide * scale
    }

    public func cornerRadius(iconSide: Double) -> Double {
        side(iconSide: iconSide) * cornerFactor
    }
}

public enum FolderPlate {
    public static let touchingScale = 1.10
    public static let readyScale = 1.24
    public static let touchingFill = 0.10
    public static let readyFill = 0.24
    public static let touchingStroke = 0.35
    public static let readyStroke = 0.90
    public static let touchingLine: Double = 1
    public static let readyLine = 2.5
    public static let contrastFill = 0.36
    public static let contrastTouchingStroke = 0.60
    public static let contrastReadyStroke = 1.0
    public static let contrastReadyLine: Double = 3
    public static let cornerFactor = 0.22
    public static let appearDuration = 0.20
    public static let dismissDuration = 0.12
    public static let reduceMotionDuration = 0.15
    public static let haloOpacity = 0.55
    public static let haloBlur = 3.5
    public static let haloExtraWidth: Double = 3

    public static func metrics(phase: FolderDropPhase, increaseContrast: Bool) -> FolderPlateMetrics {
        switch (phase, increaseContrast) {
        case (.touching, false):
            return FolderPlateMetrics(
                scale: touchingScale,
                fillOpacity: touchingFill,
                strokeOpacity: touchingStroke,
                strokeWidth: touchingLine,
                cornerFactor: cornerFactor
            )
        case (.ready, false):
            return FolderPlateMetrics(
                scale: readyScale,
                fillOpacity: readyFill,
                strokeOpacity: readyStroke,
                strokeWidth: readyLine,
                cornerFactor: cornerFactor
            )
        case (.touching, true):
            return FolderPlateMetrics(
                scale: touchingScale,
                fillOpacity: contrastFill,
                strokeOpacity: contrastTouchingStroke,
                strokeWidth: touchingLine,
                cornerFactor: cornerFactor
            )
        case (.ready, true):
            return FolderPlateMetrics(
                scale: readyScale,
                fillOpacity: contrastFill,
                strokeOpacity: contrastReadyStroke,
                strokeWidth: contrastReadyLine,
                cornerFactor: cornerFactor
            )
        }
    }

    /// Photos and bright wallpapers need a dark fringe. A dark flat fill does not.
    public static func showsHalo(ink: Ink, backdropIsPicture: Bool) -> Bool {
        backdropIsPicture || ink == .dark
    }
}

/// Where the dragged icon's picture sits, relative to the pointer on the tile.
/// Whether the floating picture should stay after the pointer goes up.
/// A folder drop must not leave a second copy of the app on the open folder.
/// A click on the wallpaper closes an open folder after the drag has been let go.
/// A picture that is still fading out does not count as the drag still being held.
public enum FolderOutsideClick {
    public static func closesFolder(folderIsOpen: Bool, dragStillHeld: Bool) -> Bool {
        folderIsOpen && !dragStillHeld
    }
}

public enum FolderDropSettle {
    public static func keepFloatingIcon(
        appIsInsideFolder: Bool,
        previewMatchesOrigin: Bool,
        reduceMotion: Bool
    ) -> Bool {
        if reduceMotion || appIsInsideFolder {
            return false
        }
        return previewMatchesOrigin
    }
}

public enum DraggedIconPoint {
    public static func pictureCenter(
        pointerX: Double,
        pointerY: Double,
        labelHeight: Double,
        labelGap: Double,
        scale: Double
    ) -> (x: Double, y: Double) {
        let lift = (labelHeight + labelGap) / 2 * scale
        return (pointerX, pointerY - lift)
    }
}

/// Folder-drop timing for one drag. The view samples this from pointer moves
/// and the existing arm clock. It does not run a timer of its own.
public struct FolderMakeWatch: Equatable, Sendable {
    private var targetID: String?
    private var accumulated: TimeInterval = 0
    private var segmentStart: TimeInterval?
    private var leftAt: TimeInterval?
    private var gapStart: TimeInterval?
    /// The reorder slot the current gap would use. A new slot starts the pause again,
    /// so a row that has already closed up is not shoved aside on the way to the next icon.
    private var gapDestination: Int?
    private var readyID: String?

    public init() {}

    public mutating func reset() {
        self = FolderMakeWatch()
    }

    public mutating func sample(
        now: TimeInterval,
        x: Double,
        y: Double,
        draggedID: String,
        draggedIsFolder: Bool,
        items: [GridItem],
        layout: LaunchGridLayout,
        hapticsEnabled: Bool,
        dwellSeconds: Double = FolderDrop.dwell
    ) -> FolderMakeResult {
        if let entered = enteredIcon(x: x, y: y, draggedID: draggedID, items: items, layout: layout) {
            clearGap()
            if draggedIsFolder {
                leaveZone(now: now)
                return FolderMakeResult(action: .reorder(slot: entered.slot), fireHaptic: false)
            }
            noteInside(id: entered.id, now: now)
            return holdResult(id: entered.id, now: now, dwellSeconds: dwellSeconds, hapticsEnabled: hapticsEnabled)
        }

        if !draggedIsFolder, let latched = hysteresisTarget(x: x, y: y, draggedID: draggedID, items: items, layout: layout) {
            clearGap()
            return holdResult(id: latched.id, now: now, dwellSeconds: dwellSeconds, hapticsEnabled: hapticsEnabled)
        }

        let slot = layout.hitSlot(x: x, y: y)
        let occupant = slot.flatMap { index -> String? in
            guard items.indices.contains(index) else { return nil }
            return items[index].id
        }

        if let occupant, occupant != draggedID, !draggedIsFolder {
            clearGap()
            leaveZone(now: now)
            return FolderMakeResult(action: .keep, fireHaptic: false)
        }

        if let slot, occupant == draggedID || draggedIsFolder {
            clearGap()
            leaveZone(now: now)
            return FolderMakeResult(action: .reorder(slot: slot), fireHaptic: false)
        }

        leaveZone(now: now)
        let destination = slot ?? layout.insertionSlot(x: x, y: y, itemCount: items.count)
        // Each new gap waits out the pause. A pause that already elapsed for a
        // different slot must not fling the icon at the end of the row aside.
        if gapStart == nil || gapDestination != destination {
            gapStart = now
            gapDestination = destination
        }
        let elapsed = now - (gapStart ?? now)
        if elapsed < FolderDrop.neighbourPause {
            return FolderMakeResult(action: .keep, fireHaptic: false)
        }
        return FolderMakeResult(action: .reorder(slot: destination), fireHaptic: false)
    }

    private mutating func clearGap() {
        gapStart = nil
        gapDestination = nil
    }

    private func enteredIcon(
        x: Double,
        y: Double,
        draggedID: String,
        items: [GridItem],
        layout: LaunchGridLayout
    ) -> (id: String, slot: Int)? {
        var best: (id: String, slot: Int, distance: Double)?
        for (slot, item) in items.enumerated() {
            if item.id == draggedID { continue }
            guard let frame = layout.iconPictureFrame(slot: slot),
                  frame.contains(x, y, outset: FolderDrop.enterOutset) else { continue }
            let dx = x - frame.centerX
            let dy = y - frame.centerY
            let distance = dx * dx + dy * dy
            if best == nil || distance < best!.distance {
                best = (item.id, slot, distance)
            }
        }
        return best.map { ($0.id, $0.slot) }
    }

    private func hysteresisTarget(
        x: Double,
        y: Double,
        draggedID: String,
        items: [GridItem],
        layout: LaunchGridLayout
    ) -> (id: String, slot: Int)? {
        guard segmentStart != nil, let targetID, targetID != draggedID else { return nil }
        guard let slot = items.firstIndex(where: { $0.id == targetID }),
              let frame = layout.iconPictureFrame(slot: slot),
              frame.contains(x, y, outset: FolderDrop.enterOutset + FolderDrop.exitMargin) else { return nil }
        return (targetID, slot)
    }

    private mutating func noteInside(id: String, now: TimeInterval) {
        if id == targetID, segmentStart != nil {
            return
        }
        if id == targetID, let leftAt, segmentStart == nil, now - leftAt <= FolderDrop.reentryGrace {
            segmentStart = now
            self.leftAt = nil
            return
        }
        targetID = id
        accumulated = 0
        segmentStart = now
        leftAt = nil
        readyID = nil
    }

    private mutating func leaveZone(now: TimeInterval) {
        if let start = segmentStart {
            accumulated += max(0, now - start)
            segmentStart = nil
            leftAt = now
            readyID = nil
            return
        }
        if let leftAt, now - leftAt > FolderDrop.reentryGrace {
            accumulated = 0
            targetID = nil
            readyID = nil
            self.leftAt = nil
        }
    }

    private mutating func holdResult(
        id: String,
        now: TimeInterval,
        dwellSeconds: Double,
        hapticsEnabled: Bool
    ) -> FolderMakeResult {
        let dwell = accumulated + (segmentStart.map { now - $0 } ?? 0)
        let phase: FolderDropPhase = dwell >= dwellSeconds ? .ready : .touching
        var fire = false
        if phase == .ready {
            if readyID != id {
                fire = hapticsEnabled
                readyID = id
            }
        } else {
            readyID = nil
        }
        return FolderMakeResult(action: .holdTarget(id: id, phase: phase), fireHaptic: fire)
    }
}
