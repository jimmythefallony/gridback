import XCTest
import GridBackCore

final class ShortcutNoticeTests: XCTestCase {
    func testSuccessShowsNoRegistrationWarning() {
        let decision = ShortcutNotices.decide(
            display: "⌃⌥G",
            registrationStatus: ShortcutNotices.registered,
            voiceOverEnabled: false,
            usesControlAndOption: true
        )
        XCTAssertEqual(decision.menuTitle, "Shortcut: ⌃⌥G")
        XCTAssertNil(decision.registrationFailure)
        XCTAssertNil(decision.voiceOverNote)
        XCTAssertFalse(decision.menuFailureOpensSettings)
    }

    func testNoAttemptYetDoesNotGuess() {
        let decision = ShortcutNotices.decide(
            display: "⌃⌥G",
            registrationStatus: nil,
            voiceOverEnabled: false,
            usesControlAndOption: true
        )
        XCTAssertNil(decision.registrationFailure)
        XCTAssertFalse(decision.menuFailureOpensSettings)
    }

    func testAlreadyRegisteredNamesTheShortcutThatFailed() {
        let message = ShortcutNotices.registrationFailure(
            shortcut: "⌘Space",
            status: ShortcutNotices.alreadyRegistered
        )
        XCTAssertEqual(message, "Couldn't set up ⌘Space. Choose another shortcut.")
        XCTAssertEqual(ShortcutNotices.alreadyRegistered, -9878)
    }

    func testAnyRealErrorWarnsAndSuccessDoesNot() {
        XCTAssertFalse(ShortcutNotices.registrationFailed(0))
        XCTAssertTrue(ShortcutNotices.registrationFailed(ShortcutNotices.alreadyRegistered))
        XCTAssertEqual(
            ShortcutNotices.registrationFailure(shortcut: "⌃⌥H", status: -50),
            "Couldn't set up ⌃⌥H. Choose another shortcut."
        )
        XCTAssertNil(ShortcutNotices.registrationFailure(shortcut: "⌃⌥H", status: 0))
    }

    func testMenuUsesTheCurrentShortcut() {
        let decision = ShortcutNotices.decide(
            display: "⌘Space",
            registrationStatus: ShortcutNotices.alreadyRegistered,
            voiceOverEnabled: false,
            usesControlAndOption: false
        )
        XCTAssertEqual(decision.menuTitle, "Shortcut: ⌘Space")
        XCTAssertNotEqual(decision.menuTitle, "Shortcut: ⌃⌥G")
        XCTAssertEqual(decision.registrationFailure, "Couldn't set up ⌘Space. Choose another shortcut.")
        XCTAssertTrue(decision.menuFailureOpensSettings)
    }

    func testVoiceOverNoteOnlyWhenVoiceOverUsesTheShortcutModifiers() {
        let on = ShortcutNotices.decide(
            display: "⌃⌥G",
            registrationStatus: ShortcutNotices.registered,
            voiceOverEnabled: true,
            usesControlAndOption: true
        )
        XCTAssertEqual(
            on.voiceOverNote,
            "Control-Option is used by VoiceOver. You may want to choose another shortcut."
        )
        XCTAssertNil(on.registrationFailure)

        let voiceOverOff = ShortcutNotices.voiceOverNote(voiceOverEnabled: false, usesControlAndOption: true)
        XCTAssertNil(voiceOverOff)
        let otherModifiers = ShortcutNotices.voiceOverNote(voiceOverEnabled: true, usesControlAndOption: false)
        XCTAssertNil(otherModifiers)
    }

    func testFailureAndVoiceOverNoteCanBothShow() {
        let decision = ShortcutNotices.decide(
            display: "⌃⌥G",
            registrationStatus: ShortcutNotices.alreadyRegistered,
            voiceOverEnabled: true,
            usesControlAndOption: true
        )
        XCTAssertEqual(decision.registrationFailure, "Couldn't set up ⌃⌥G. Choose another shortcut.")
        XCTAssertNotNil(decision.voiceOverNote)
    }

    #if DEBUG
    func testSimulatedFailureUsesTheNormalNotice() {
        XCTAssertFalse(HotkeyFailureSimulation.isEnabled(arguments: ["GridBack"]))
        XCTAssertFalse(HotkeyFailureSimulation.isEnabled(arguments: [
            "-GridBackSimulateHotkeyFailure", "NO"
        ]))
        XCTAssertTrue(HotkeyFailureSimulation.isEnabled(arguments: [
            "-GridBackSimulateHotkeyFailure YES"
        ]))
        XCTAssertTrue(HotkeyFailureSimulation.isEnabled(arguments: [
            "-GridBackSimulateHotkeyFailure", "YES"
        ]))
        XCTAssertTrue(HotkeyFailureSimulation.isEnabled(arguments: [
            "-GridBackSimulateHotkeyFailure"
        ]))
        XCTAssertEqual(HotkeyFailureSimulation.status, ShortcutNotices.alreadyRegistered)

        let decision = ShortcutNotices.decide(
            display: "⌥G",
            registrationStatus: HotkeyFailureSimulation.status,
            voiceOverEnabled: false,
            usesControlAndOption: false
        )
        XCTAssertEqual(decision.menuTitle, "Shortcut: ⌥G")
        XCTAssertEqual(decision.registrationFailure, "Couldn't set up ⌥G. Choose another shortcut.")
        XCTAssertTrue(decision.menuFailureOpensSettings)
        XCTAssertNil(decision.voiceOverNote)
    }
    #endif

    func testControlAndOptionDetection() {
        XCTAssertTrue(ShortcutChord.default.usesControlAndOption)
        XCTAssertTrue(ShortcutChord(
            keyCode: 5,
            carbonModifiers: ShortcutChord.controlModifier | ShortcutChord.optionModifier | ShortcutChord.shiftModifier,
            keyLabel: "G"
        ).usesControlAndOption)
        XCTAssertFalse(ShortcutChord(
            keyCode: 5,
            carbonModifiers: ShortcutChord.commandModifier,
            keyLabel: "G"
        ).usesControlAndOption)
        XCTAssertFalse(ShortcutChord(
            keyCode: 5,
            carbonModifiers: ShortcutChord.controlModifier,
            keyLabel: "G"
        ).usesControlAndOption)
        XCTAssertFalse(ShortcutChord(
            keyCode: 5,
            carbonModifiers: ShortcutChord.optionModifier,
            keyLabel: "G"
        ).usesControlAndOption)
    }
}

final class ShortcutRecordingTests: XCTestCase {
    private let chord = ShortcutChord(
        keyCode: 5,
        carbonModifiers: ShortcutChord.commandModifier,
        keyLabel: "G"
    )

    func testIgnoresKeysWhenNotRecordingOrSurfaceIsNotKey() {
        XCTAssertEqual(step(isRecording: false, surfaceIsKey: true, keyCode: 5), .pass)
        XCTAssertEqual(step(isRecording: true, surfaceIsKey: false, keyCode: 5), .pass)
        XCTAssertEqual(
            step(isRecording: false, surfaceIsKey: true, keyCode: SearchKeyRouting.escapeKeyCode),
            .pass
        )
    }

    func testRepeatIsSwallowedAndEscapeCancels() {
        XCTAssertEqual(step(isRecording: true, surfaceIsKey: true, isRepeat: true, keyCode: 5), .swallow)
        XCTAssertEqual(
            step(
                isRecording: true,
                surfaceIsKey: true,
                keyCode: SearchKeyRouting.escapeKeyCode,
                interpreted: .success(chord)
            ),
            .cancel
        )
    }

    func testAdoptsAChordAndRejectsABadOne() {
        XCTAssertEqual(
            step(isRecording: true, surfaceIsKey: true, keyCode: 5, interpreted: .success(chord)),
            .adopt(chord)
        )
        XCTAssertEqual(
            step(isRecording: true, surfaceIsKey: true, keyCode: 5, interpreted: .failure(.needsModifier)),
            .reject(.needsModifier)
        )
    }

    private func step(
        isRecording: Bool,
        surfaceIsKey: Bool,
        isRepeat: Bool = false,
        keyCode: UInt16,
        interpreted: Result<ShortcutChord, ShortcutRejection> = .failure(.needsModifier)
    ) -> ShortcutRecording.Step {
        ShortcutRecording.step(
            isRecording: isRecording,
            surfaceIsKey: surfaceIsKey,
            isRepeat: isRepeat,
            keyCode: keyCode,
            interpreted: interpreted
        )
    }
}
