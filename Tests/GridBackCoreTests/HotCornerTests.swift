import XCTest
import GridBackCore

final class HotCornerTests: XCTestCase {
    func testDefaultIsOffAndLabelsArePlain() {
        XCTAssertEqual(HotCorner.load(from: emptyDefaults()), .off)
        XCTAssertEqual(HotCorner.allCases.map(\.displayLabel), [
            "Off", "Top Left", "Top Right", "Bottom Left", "Bottom Right"
        ])
        XCTAssertEqual(HotCorner.topLeft.dockCornerKey, "wvous-tl-corner")
        XCTAssertEqual(HotCorner.topRight.dockModifierKey, "wvous-tr-corner-modifier")
        XCTAssertNil(HotCorner.off.dockCornerKey)
    }

    func testPersistenceRoundTripAndUnknownValueStayOff() {
        let defaults = emptyDefaults()
        HotCorner.bottomRight.save(to: defaults)
        XCTAssertEqual(HotCorner.load(from: defaults), .bottomRight)
        defaults.set("not-a-corner", forKey: HotCorner.defaultsKey)
        XCTAssertEqual(HotCorner.load(from: defaults), .off)
        defaults.removeObject(forKey: HotCorner.defaultsKey)
        XCTAssertEqual(HotCorner.load(from: defaults), .off)
    }

    func testSingleDisplayKeepsEveryCornerOuter() {
        let display = ScreenRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .topLeft, displays: [display]),
            [ScreenPoint(x: 0, y: 900)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .bottomRight, displays: [display]),
            [ScreenPoint(x: 1440, y: 0)]
        )
    }

    func testSideBySideDisplaysSkipTheSharedSeam() {
        let left = ScreenRect(x: 0, y: 0, width: 1000, height: 800)
        let right = ScreenRect(x: 1000, y: 0, width: 1000, height: 800)
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .topLeft, displays: [left, right]),
            [ScreenPoint(x: 0, y: 800)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .topRight, displays: [left, right]),
            [ScreenPoint(x: 2000, y: 800)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .bottomLeft, displays: [left, right]),
            [ScreenPoint(x: 0, y: 0)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .bottomRight, displays: [left, right]),
            [ScreenPoint(x: 2000, y: 0)]
        )
    }

    func testStackedDisplaysSkipTheSharedSeam() {
        let bottom = ScreenRect(x: 0, y: 0, width: 1000, height: 800)
        let top = ScreenRect(x: 0, y: 800, width: 1000, height: 800)
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .topLeft, displays: [bottom, top]),
            [ScreenPoint(x: 0, y: 1600)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .bottomLeft, displays: [bottom, top]),
            [ScreenPoint(x: 0, y: 0)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .topRight, displays: [bottom, top]),
            [ScreenPoint(x: 1000, y: 1600)]
        )
        XCTAssertEqual(
            HotCornerGeometry.outerCorners(corner: .bottomRight, displays: [bottom, top]),
            [ScreenPoint(x: 1000, y: 0)]
        )
    }

    func testHitZoneIsSixPointsFromTheOuterCorner() {
        let display = ScreenRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(HotCornerGeometry.hitRadius, 6)
        XCTAssertNotNil(
            HotCornerGeometry.hitCorner(
                at: ScreenPoint(x: 0, y: 800),
                corner: .topLeft,
                displays: [display]
            )
        )
        XCTAssertNotNil(
            HotCornerGeometry.hitCorner(
                at: ScreenPoint(x: 6, y: 800),
                corner: .topLeft,
                displays: [display]
            )
        )
        XCTAssertNil(
            HotCornerGeometry.hitCorner(
                at: ScreenPoint(x: 6.1, y: 800),
                corner: .topLeft,
                displays: [display]
            )
        )
        XCTAssertNil(
            HotCornerGeometry.hitCorner(
                at: ScreenPoint(x: 1000, y: 800),
                corner: .topLeft,
                displays: [display]
            )
        )
    }

    func testDwellTriggersAfterOneHundredEightyMilliseconds() {
        let harness = Harness(corner: .topLeft)
        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        XCTAssertEqual(harness.triggers, 0)
        XCTAssertEqual(harness.timing.scheduledDelay, HotCornerStateMachine.dwell)
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)
    }

    func testLeavingBeforeDwellCancelsWithNoTrigger() {
        let harness = Harness(corner: .topLeft)
        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        harness.timing.advance(0.1)
        harness.machine.pointerMoved(to: ScreenPoint(x: 40, y: 760))
        XCTAssertNil(harness.timing.pending)
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 0)
    }

    func testOffAndSuppressionIgnoreTheCorner() {
        let off = Harness(corner: .off)
        off.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        XCTAssertNil(off.timing.pending)
        XCTAssertEqual(off.triggers, 0)

        let suppressed = Harness(corner: .topLeft)
        suppressed.suppressed = true
        suppressed.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        XCTAssertNil(suppressed.timing.pending)

        let duringDwell = Harness(corner: .topLeft)
        duringDwell.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        duringDwell.suppressed = true
        duringDwell.timing.advance(HotCornerStateMachine.dwell)
        duringDwell.timing.fire()
        XCTAssertEqual(duringDwell.triggers, 0)
    }

    func testRetriggerNeedsFortyFourPointsAndSevenTenths() {
        let harness = Harness(corner: .topLeft)
        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)

        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)

        harness.timing.advance(HotCornerStateMachine.cooldown)
        harness.machine.pointerMoved(to: ScreenPoint(x: 20, y: 780))
        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)

        harness.machine.pointerMoved(to: ScreenPoint(x: 50, y: 750))
        harness.machine.pointerMoved(to: ScreenPoint(x: 0, y: 800))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 2)
    }

    func testCooldownAloneDoesNotRetriggerWhileStillNearTheCorner() {
        let harness = Harness(corner: .bottomRight)
        harness.machine.pointerMoved(to: ScreenPoint(x: 1000, y: 0))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)

        harness.timing.advance(HotCornerStateMachine.cooldown + 1)
        harness.machine.pointerMoved(to: ScreenPoint(x: 1000, y: 0))
        harness.timing.advance(HotCornerStateMachine.dwell)
        harness.timing.fire()
        XCTAssertEqual(harness.triggers, 1)
    }

    func testSharedSeamDoesNotStartADwell() {
        let left = ScreenRect(x: 0, y: 0, width: 1000, height: 800)
        let right = ScreenRect(x: 1000, y: 0, width: 1000, height: 800)
        let harness = Harness(corner: .topRight, displays: [left, right])
        harness.machine.pointerMoved(to: ScreenPoint(x: 1000, y: 800))
        XCTAssertNil(harness.timing.pending)
        harness.machine.pointerMoved(to: ScreenPoint(x: 2000, y: 800))
        XCTAssertNotNil(harness.timing.pending)
    }

    func testDockConflictNoteOnlyWhenTheCornerIsTakenWithNoModifier() {
        XCTAssertFalse(DockHotCornerConflict.isActive(action: 0, modifier: 0))
        XCTAssertFalse(DockHotCornerConflict.isActive(action: 1, modifier: 0))
        XCTAssertFalse(DockHotCornerConflict.isActive(action: 2, modifier: 1))
        XCTAssertTrue(DockHotCornerConflict.isActive(action: 2, modifier: 0))
        XCTAssertNil(DockHotCornerConflict.note(chosen: .off, action: 2, modifier: 0))
        XCTAssertNil(DockHotCornerConflict.note(chosen: .topLeft, action: 1, modifier: 0))
        XCTAssertEqual(
            DockHotCornerConflict.note(chosen: .topLeft, action: 4, modifier: 0),
            "macOS also uses the top left corner. Keep both, pick another corner, or change it in macOS."
        )
        XCTAssertEqual(
            DockHotCornerConflict.note(chosen: .bottomRight, action: 4, modifier: 0),
            "macOS also uses the bottom right corner. Keep both, pick another corner, or change it in macOS."
        )
        XCTAssertNil(DockHotCornerConflict.note(chosen: .bottomRight, action: 4, modifier: 262144))
    }

    private func emptyDefaults() -> UserDefaults {
        let name = "GridBackHotCornerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

private final class FakeHotCornerTiming: HotCornerTiming {
    var now: TimeInterval = 0
    var pending: (() -> Void)?
    var scheduledDelay: TimeInterval?

    func scheduleDwell(after delay: TimeInterval, fire: @escaping () -> Void) {
        scheduledDelay = delay
        pending = fire
    }

    func cancelDwell() {
        pending = nil
        scheduledDelay = nil
    }

    func advance(_ interval: TimeInterval) {
        now += interval
    }

    func fire() {
        let work = pending
        pending = nil
        work?()
    }
}

private final class Harness {
    let timing = FakeHotCornerTiming()
    var triggers = 0
    var suppressed = false
    let machine: HotCornerStateMachine

    init(
        corner: HotCorner,
        displays: [ScreenRect] = [ScreenRect(x: 0, y: 0, width: 1000, height: 800)]
    ) {
        machine = HotCornerStateMachine(
            timing: timing,
            corner: corner,
            displays: displays,
            isSuppressed: { false },
            onTrigger: {}
        )
        machine.isSuppressed = { [unowned self] in self.suppressed }
        machine.onTrigger = { [unowned self] in self.triggers += 1 }
    }
}
