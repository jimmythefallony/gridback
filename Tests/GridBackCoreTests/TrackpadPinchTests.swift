import XCTest
import GridBackCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

final class TrackpadPinchTests: XCTestCase {
    func testDefaultIsOffAndUnknownValueStaysOff() {
        XCTAssertFalse(TrackpadPinchSetting.load(from: emptyDefaults()))
        XCTAssertEqual(TrackpadPinchSetting.title, "Trackpad pinch")
        XCTAssertEqual(
            TrackpadPinchSetting.detail,
            "Pinch in with 4 or 5 fingers to open, pinch out to close"
        )
        XCTAssertEqual(
            TrackpadPinchSetting.systemGestureNote,
            "If macOS opens Apps at the same time, turn off Apps in System Settings → Trackpad → More Gestures."
        )
    }

    func testPersistenceRoundTrip() {
        let defaults = emptyDefaults()
        TrackpadPinchSetting.save(true, to: defaults)
        XCTAssertTrue(TrackpadPinchSetting.load(from: defaults))
        TrackpadPinchSetting.save(false, to: defaults)
        XCTAssertFalse(TrackpadPinchSetting.load(from: defaults))
        defaults.set("yes", forKey: TrackpadPinchSetting.defaultsKey)
        XCTAssertFalse(TrackpadPinchSetting.load(from: defaults))
        defaults.removeObject(forKey: TrackpadPinchSetting.defaultsKey)
        XCTAssertFalse(TrackpadPinchSetting.load(from: defaults))
    }

    func testTouchLayoutOffsetsMatchTheNinetySixByteRecord() {
        XCTAssertEqual(MultitouchTouchLayout.stride, 96)
        XCTAssertEqual(MultitouchTouchLayout.timestampOffset, 8)
        XCTAssertEqual(MultitouchTouchLayout.stateOffset, 20)
        XCTAssertEqual(MultitouchTouchLayout.normalizedXOffset, 32)
        XCTAssertEqual(MultitouchTouchLayout.normalizedYOffset, 36)
        XCTAssertTrue(MultitouchTouchLayout.isTouching(state: 3))
        XCTAssertTrue(MultitouchTouchLayout.isTouching(state: 4))
        XCTAssertFalse(MultitouchTouchLayout.isTouching(state: 2))
        XCTAssertFalse(MultitouchTouchLayout.isTouching(state: 5))
        XCTAssertFalse(MultitouchTouchLayout.isTouching(state: 7))
    }

    func testSpreadIsMeanDistanceFromTheCentroid() {
        let square = fingers(count: 4, radius: 0.2)
        XCTAssertEqual(TrackpadPinchGeometry.spread(of: square), 0.2, accuracy: 0.000_1)
        XCTAssertEqual(TrackpadPinchGeometry.spread(of: []), 0)
    }

    func testFourFingerPinchInOpensWhenClosed() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.12, at: 0.08), .open)
        XCTAssertEqual(harness.last, .open)
    }

    func testFiveFingerPinchInOpensWhenClosed() {
        let harness = Harness()
        harness.settle(count: 5, radius: 0.22, at: 0)
        XCTAssertEqual(harness.pinch(count: 5, radius: 0.12, at: 0.08), .open)
        XCTAssertEqual(harness.last, .open)
    }

    func testPinchOutClosesWhenOpen() {
        let harness = Harness(gridIsOpen: true)
        harness.settle(count: 4, radius: 0.12, at: 0)
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.22, at: 0.08), .close)
        XCTAssertEqual(harness.last, .close)
    }

    func testFiveFingerPinchOutClosesWhenOpen() {
        let harness = Harness(gridIsOpen: true)
        harness.settle(count: 5, radius: 0.12, at: 0)
        XCTAssertEqual(harness.pinch(count: 5, radius: 0.22, at: 0.08), .close)
        XCTAssertEqual(harness.last, .close)
    }

    func testPinchOutIsIgnoredWhenClosed() {
        let harness = Harness(gridIsOpen: false)
        harness.settle(count: 4, radius: 0.12, at: 0)
        XCTAssertNil(harness.pinch(count: 4, radius: 0.24, at: 0.08))
        XCTAssertNil(harness.last)
    }

    func testPinchInIsIgnoredWhenOpen() {
        let harness = Harness(gridIsOpen: true)
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertNil(harness.pinch(count: 4, radius: 0.10, at: 0.08))
        XCTAssertNil(harness.last)
    }

    func testOneTwoAndThreeFingerPinchesAreIgnored() {
        for count in 1...3 {
            let opening = Harness()
            opening.settle(count: count, radius: 0.22, at: 0)
            XCTAssertNil(opening.pinch(count: count, radius: 0.10, at: 0.08), "count \(count) should not open")

            let closing = Harness(gridIsOpen: true)
            closing.settle(count: count, radius: 0.12, at: 0)
            XCTAssertNil(closing.pinch(count: count, radius: 0.24, at: 0.08), "count \(count) should not close")
        }
    }

    func testSixFingersAreIgnored() {
        let harness = Harness()
        harness.settle(count: 6, radius: 0.22, at: 0)
        XCTAssertNil(harness.pinch(count: 6, radius: 0.10, at: 0.08))
        XCTAssertNil(harness.last)
    }

    func testRestingFingersAreIgnored() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.04, at: 0)
        XCTAssertNil(harness.pinch(count: 4, radius: 0.02, at: 0.08))
        XCTAssertNil(harness.last)
    }

    func testJitterDoesNotTrigger() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.20, at: 0)
        XCTAssertNil(harness.pinch(count: 4, radius: 0.195, at: 0.04))
        XCTAssertNil(harness.pinch(count: 4, radius: 0.205, at: 0.06))
        XCTAssertNil(harness.pinch(count: 4, radius: 0.198, at: 0.08))
        XCTAssertNil(harness.last)
    }

    func testOneFrameFingerCountFlickerDoesNotCancelThePinch() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertNil(harness.machine.process(touches: fingers(count: 3, radius: 0.22), at: 0.05))
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.12, at: 0.08), .open)
        XCTAssertEqual(harness.last, .open)
    }

    func testSustainedDropBelowFourFingersCancelsThePinch() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertNil(harness.machine.process(touches: fingers(count: 3, radius: 0.22), at: 0.04))
        XCTAssertNil(harness.machine.process(touches: fingers(count: 3, radius: 0.18), at: 0.05))
        XCTAssertNil(harness.pinch(count: 4, radius: 0.12, at: 0.10))
        XCTAssertNil(harness.last)
    }

    func testContinuousGestureDoesNotDoubleTrigger() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.12, at: 0.08), .open)
        XCTAssertEqual(harness.last, .open)

        harness.machine.gridIsOpen = true
        XCTAssertNil(harness.pinch(count: 4, radius: 0.24, at: 0.20))
        XCTAssertEqual(harness.triggers, [.open])
    }

    func testRetriggerNeedsLiftAndCooldown() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.12, at: 0.08), .open)
        XCTAssertEqual(harness.triggers, [.open])

        harness.lift(at: 0.20)
        harness.machine.gridIsOpen = true
        harness.settle(count: 4, radius: 0.12, at: 0.30)
        XCTAssertNil(harness.pinch(count: 4, radius: 0.24, at: 0.40))
        XCTAssertEqual(harness.triggers, [.open], "cooldown has not finished")

        harness.lift(at: 0.50)
        harness.settle(count: 4, radius: 0.12, at: 0.08 + TrackpadPinchStateMachine.cooldown)
        XCTAssertEqual(
            harness.pinch(count: 4, radius: 0.24, at: 0.20 + TrackpadPinchStateMachine.cooldown),
            .close
        )
        XCTAssertEqual(harness.triggers, [.open, .close])
    }

    func testCooldownAloneDoesNotRetriggerWhileFingersStayDown() {
        let harness = Harness()
        harness.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertEqual(harness.pinch(count: 4, radius: 0.12, at: 0.08), .open)
        harness.machine.gridIsOpen = true
        XCTAssertNil(harness.pinch(count: 4, radius: 0.24, at: 0.08 + TrackpadPinchStateMachine.cooldown + 0.2))
        XCTAssertEqual(harness.triggers, [.open])
    }

    func testFullscreenSuppressionBlocksOpenButNotClose() {
        let opening = Harness()
        opening.suppressed = true
        opening.settle(count: 4, radius: 0.22, at: 0)
        XCTAssertNil(opening.pinch(count: 4, radius: 0.12, at: 0.08))
        XCTAssertNil(opening.last)

        let closing = Harness(gridIsOpen: true)
        closing.suppressed = true
        closing.settle(count: 4, radius: 0.12, at: 0)
        XCTAssertEqual(closing.pinch(count: 4, radius: 0.24, at: 0.08), .close)
        XCTAssertEqual(closing.last, .close)
    }

    func testCooldownMatchesHotCornerPause() {
        XCTAssertEqual(TrackpadPinchStateMachine.cooldown, 0.7)
        XCTAssertEqual(HotCornerStateMachine.cooldown, 0.7)
    }

    private func emptyDefaults() -> UserDefaults {
        let name = "GridBackTrackpadPinchTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

/// Places `count` fingers evenly on a circle of `radius` around the trackpad centre.
private func fingers(count: Int, radius: Double, centerX: Double = 0.5, centerY: Double = 0.5) -> [TrackpadTouchPoint] {
    (0..<count).map { index in
        let angle = (Double(index) / Double(count)) * 2 * Double.pi
        return TrackpadTouchPoint(
            x: centerX + radius * cos(angle),
            y: centerY + radius * sin(angle)
        )
    }
}

private final class Harness {
    var suppressed = false
    var triggers: [TrackpadPinchTrigger] = []
    let machine: TrackpadPinchStateMachine

    var last: TrackpadPinchTrigger? { triggers.last }

    init(gridIsOpen: Bool = false) {
        machine = TrackpadPinchStateMachine(gridIsOpen: gridIsOpen)
        machine.isOpenSuppressed = { [unowned self] in self.suppressed }
    }

    func settle(count: Int, radius: Double, at timestamp: TimeInterval) {
        for step in 0..<TrackpadPinchStateMachine.settleFrames {
            record(machine.process(touches: fingers(count: count, radius: radius), at: timestamp + Double(step) * 0.01))
        }
    }

    @discardableResult
    func pinch(count: Int, radius: Double, at timestamp: TimeInterval) -> TrackpadPinchTrigger? {
        let trigger = machine.process(touches: fingers(count: count, radius: radius), at: timestamp)
        record(trigger)
        return trigger
    }

    func lift(at timestamp: TimeInterval) {
        record(machine.process(touches: [], at: timestamp))
        record(machine.process(touches: [], at: timestamp + 0.01))
    }

    private func record(_ trigger: TrackpadPinchTrigger?) {
        if let trigger {
            triggers.append(trigger)
        }
    }
}
