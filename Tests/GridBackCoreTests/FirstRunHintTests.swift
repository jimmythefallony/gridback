import XCTest
import GridBackCore

final class FirstRunHintTests: XCTestCase {
    func testBrandNewInstallShowsTheHint() {
        let history = FirstRunHint.history(hadStateFileAtLaunch: false, savedFlag: nil)
        XCTAssertEqual(history, .noSavedState)
        XCTAssertTrue(FirstRunHint.shouldPresent(history: history, force: false))
    }

    func testUpdateFromAPreviousVersionDoesNotShowTheHint() {
        // An older state.json has no firstRunHintShown key. A missing flag is not "not shown yet".
        let history = FirstRunHint.history(hadStateFileAtLaunch: true, savedFlag: nil)
        XCTAssertEqual(history, .previousVersion)
        XCTAssertFalse(FirstRunHint.shouldPresent(history: history, force: false))
    }

    func testCrashBeforeTheHintStillShowsIt() {
        let history = FirstRunHint.history(hadStateFileAtLaunch: true, savedFlag: false)
        XCTAssertEqual(history, .recorded(shown: false))
        XCTAssertTrue(FirstRunHint.shouldPresent(history: history, force: false))
    }

    func testHintAlreadyShownDoesNotShowAgain() {
        let history = FirstRunHint.history(hadStateFileAtLaunch: true, savedFlag: true)
        XCTAssertFalse(FirstRunHint.shouldPresent(history: history, force: false))
    }

    func testForceShowsAgainAfterItWasShownAndOnAnUpdate() {
        XCTAssertTrue(FirstRunHint.shouldPresent(history: .recorded(shown: true), force: true))
        XCTAssertTrue(FirstRunHint.shouldPresent(history: .previousVersion, force: true))
    }

    func testCopyUsesTheShortcutItIsGiven() {
        let content = FirstRunHint.content(variant: .welcome, shortcutDisplay: "⌘R")
        XCTAssertEqual(content.title, "Open GridBack anytime")
        XCTAssertEqual(
            content.message,
            "Press ⌘R now to check it works. If nothing happens, choose another shortcut."
        )
        XCTAssertEqual(content.footnote, "Closes by itself when you press the shortcut.")
        XCTAssertEqual(content.secondaryButton, "Change…")
        XCTAssertEqual(content.secondaryAction, .revealRecorder)
        XCTAssertEqual(content.primaryButton, "Done")
        XCTAssertEqual(content.primaryAction, .dismiss)
        XCTAssertTrue(content.primaryIsDefault)
        XCTAssertFalse(content.message.contains("⌃⌥G"))
        XCTAssertFalse(content.title.contains("⌃⌥G"))
    }

    func testCopyNamesTheCurrentShortcutWhenThatIsTheDefault() {
        let display = ShortcutChord.default.displayString
        let content = FirstRunHint.content(variant: .welcome, shortcutDisplay: display)
        XCTAssertEqual(
            content.message,
            "Press \(display) now to check it works. If nothing happens, choose another shortcut."
        )
    }

    func testWelcomeWhenRegistrationSucceeded() {
        XCTAssertEqual(
            FirstRunHint.variant(registrationStatus: ShortcutNotices.registered, voiceOverEnabled: false, usesControlAndOption: true),
            .welcome
        )
        XCTAssertEqual(
            FirstRunHint.variant(registrationStatus: nil, voiceOverEnabled: true, usesControlAndOption: true),
            .voiceOver
        )
        XCTAssertEqual(
            FirstRunHint.variant(registrationStatus: ShortcutNotices.registered, voiceOverEnabled: true, usesControlAndOption: false),
            .welcome
        )
    }

    func testVoiceOverWhenControlOptionIsInUse() {
        XCTAssertEqual(
            FirstRunHint.variant(
                registrationStatus: ShortcutNotices.registered,
                voiceOverEnabled: true,
                usesControlAndOption: true
            ),
            .voiceOver
        )
        XCTAssertEqual(FirstRunHint.recorder(for: .voiceOver), .untilSaved)
    }

    func testRealRegistrationErrorWinsOverVoiceOver() {
        let status = ShortcutNotices.alreadyRegistered
        XCTAssertEqual(
            FirstRunHint.variant(registrationStatus: status, voiceOverEnabled: true, usesControlAndOption: true),
            .registrationFailed
        )
        XCTAssertEqual(
            FirstRunHint.variant(registrationStatus: -50, voiceOverEnabled: false, usesControlAndOption: false),
            .registrationFailed
        )
        XCTAssertEqual(FirstRunHint.recorder(for: .registrationFailed), .onRequest)
        XCTAssertEqual(FirstRunHint.recorder(for: .welcome), .onRequest)
    }

    func testRegistrationFailureCopyNamesTheShortcut() {
        let content = FirstRunHint.content(variant: .registrationFailed, shortcutDisplay: "⌥Space")
        XCTAssertEqual(content.title, "Couldn't set up ⌥Space")
        XCTAssertEqual(content.message, "Choose another shortcut.")
        XCTAssertNil(content.footnote)
        XCTAssertEqual(content.secondaryButton, "Later")
        XCTAssertEqual(content.secondaryAction, .dismiss)
        XCTAssertEqual(content.primaryButton, "Choose Shortcut…")
        XCTAssertEqual(content.primaryAction, .revealRecorder)
        XCTAssertTrue(content.primaryIsDefault)
        XCTAssertFalse(content.title.contains("⌃⌥G"))
    }

    func testVoiceOverCopy() {
        let content = FirstRunHint.content(variant: .voiceOver, shortcutDisplay: "⌃⌥G")
        XCTAssertEqual(
            "\(content.title). \(content.message)",
            "Choose a shortcut for GridBack. Control-Option is used by VoiceOver."
        )
        XCTAssertEqual(content.secondaryButton, "Later")
        XCTAssertEqual(content.secondaryAction, .dismiss)
        XCTAssertEqual(content.primaryButton, "Save")
        XCTAssertEqual(content.primaryAction, .saveShortcut)
        XCTAssertTrue(content.primaryIsDefault)
        XCTAssertNil(content.footnote)
    }

    func testDelayIsOneShotFromLaunchOrJustAfterTheImportAlert() {
        XCTAssertEqual(FirstRunHint.launchDelay, 1)
        XCTAssertEqual(FirstRunHint.afterImportAlert, 0.3)
        XCTAssertEqual(FirstRunHint.presentationDelay(importAlertShown: false, secondsSinceLaunch: 0.25), 0.75)
        XCTAssertEqual(FirstRunHint.presentationDelay(importAlertShown: false, secondsSinceLaunch: 2), 0)
        XCTAssertEqual(FirstRunHint.presentationDelay(importAlertShown: true, secondsSinceLaunch: 8), 0.3)
    }

    func testOldStateFileHasNoHintFlagAndTheFlagRoundTrips() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-hint-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PersistenceStore(directoryURL: directory)
        let older = """
        {"layout":{"metrics":{"columns":7,"rows":5},"pages":[]},"shortcut":{"carbonModifiers":6144,"keyCode":5,"keyLabel":"G"},"version":2}
        """
        try Data(older.utf8).write(to: store.stateURL)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertNil(loaded.firstRunHintShown)
        XCTAssertEqual(
            FirstRunHint.history(hadStateFileAtLaunch: true, savedFlag: loaded.firstRunHintShown),
            .previousVersion
        )

        var pending = loaded
        pending.firstRunHintShown = false
        try store.save(pending)
        let savedFalse = try XCTUnwrap(store.load())
        XCTAssertEqual(savedFalse.firstRunHintShown, false)
        let falseJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.stateURL)) as? [String: Any])
        XCTAssertEqual(falseJSON[PersistedState.firstRunHintShownKey] as? Bool, false)

        var shown = pending
        shown.firstRunHintShown = true
        try store.save(shown)
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.firstRunHintShown, true)
        XCTAssertEqual(saved.repaired().firstRunHintShown, true)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.stateURL)) as? [String: Any])
        XCTAssertEqual(json[PersistedState.firstRunHintShownKey] as? Bool, true)
    }

    func testOnlyClosingTheTipCountsAsShown() {
        let closed = FirstRunHint.step(.userClosed, userDismissed: false)
        XCTAssertEqual(closed, .finish)
        XCTAssertTrue(FirstRunHint.persistsShown(closed))
        XCTAssertNil(FirstRunHint.placement(closed, windowShowing: true))
        XCTAssertEqual(FirstRunHint.step(.userClosed, userDismissed: true), .ignore)
        XCTAssertFalse(FirstRunHint.persistsShown(.show))
        XCTAssertFalse(FirstRunHint.persistsShown(.reshow))
        XCTAssertFalse(FirstRunHint.persistsShown(.skip))
    }

    func testSpaceChangeShowsTheTipAgainWithoutClosingItForGood() {
        let step = FirstRunHint.step(
            .spaceChanged(popoverShowing: true, statusItemVisible: true),
            userDismissed: false
        )
        XCTAssertEqual(step, .reshow)
        XCTAssertEqual(FirstRunHint.placement(step, windowShowing: false), .popover)
        XCTAssertFalse(FirstRunHint.persistsShown(step))
        XCTAssertEqual(
            FirstRunHint.step(
                .spaceChanged(popoverShowing: true, statusItemVisible: true),
                userDismissed: true
            ),
            .ignore
        )
    }

    func testSpaceChangeSkipsAHiddenIconAndShowsWhenItReturns() {
        XCTAssertEqual(
            FirstRunHint.step(
                .spaceChanged(popoverShowing: true, statusItemVisible: false),
                userDismissed: false
            ),
            .skip
        )
        XCTAssertEqual(
            FirstRunHint.step(
                .spaceChanged(popoverShowing: false, statusItemVisible: false),
                userDismissed: false
            ),
            .skip
        )
        let returned = FirstRunHint.step(
            .spaceChanged(popoverShowing: false, statusItemVisible: true),
            userDismissed: false
        )
        XCTAssertEqual(returned, .show)
        XCTAssertEqual(FirstRunHint.placement(returned, windowShowing: true), .popover)
        XCTAssertFalse(FirstRunHint.persistsShown(returned))
    }

    func testHiddenIconUsesACentredWindowWithoutClosingTheTipForGood() {
        let hidden = FirstRunHint.step(
            .spaceChanged(popoverShowing: false, statusItemVisible: false),
            userDismissed: false
        )
        XCTAssertEqual(hidden, .skip)
        XCTAssertEqual(FirstRunHint.placement(hidden, windowShowing: false), .window)
        XCTAssertEqual(FirstRunHint.placement(hidden, windowShowing: true), .keepWindow)
        XCTAssertFalse(FirstRunHint.persistsShown(hidden))

        let wasPopover = FirstRunHint.step(
            .spaceChanged(popoverShowing: true, statusItemVisible: false),
            userDismissed: false
        )
        XCTAssertEqual(FirstRunHint.placement(wasPopover, windowShowing: false), .window)
        XCTAssertFalse(FirstRunHint.persistsShown(wasPopover))
    }

    #if DEBUG
    func testDebugArgumentShowsTheHintAgain() {
        XCTAssertEqual(FirstRunHintDebug.launchArgument, "-GridBackShowFirstRunHint")
        XCTAssertFalse(FirstRunHintDebug.isEnabled(arguments: ["GridBack"]))
        XCTAssertFalse(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint", "NO"]))
        XCTAssertTrue(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint YES"]))
        XCTAssertTrue(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint", "YES"]))
        XCTAssertTrue(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint"]))
        XCTAssertTrue(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint", "-Other"]))
        // A following flag does not turn this one off. The bare name means on, same as the hotkey switch.
        XCTAssertTrue(FirstRunHintDebug.isEnabled(arguments: ["-GridBackShowFirstRunHint", "-GridBackSimulateHotkeyFailure", "YES"]))
    }

    func testSimulatedHotkeyFailureSelectsTheErrorVariant() {
        XCTAssertEqual(
            FirstRunHint.variant(
                registrationStatus: HotkeyFailureSimulation.status,
                voiceOverEnabled: true,
                usesControlAndOption: true
            ),
            .registrationFailed
        )
        let content = FirstRunHint.content(
            variant: .registrationFailed,
            shortcutDisplay: ShortcutChord.default.displayString
        )
        XCTAssertEqual(content.title, "Couldn't set up \(ShortcutChord.default.displayString)")
        XCTAssertEqual(content.primaryButton, "Choose Shortcut…")
    }
    #endif

    func testVisibleIconInTheMenuBarCanAnchorTheTip() {
        let display = plainDisplay()
        let button = ScreenRect(x: 1200, y: 880, width: 24, height: 22)
        XCTAssertFalse(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: button, displays: [display]))
    }

    func testHiddenWhenTheStatusItemIsNotVisible() {
        let button = ScreenRect(x: 1200, y: 880, width: 24, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: false, buttonFrame: button, displays: [plainDisplay()]))
    }

    func testHiddenWhenTheButtonWindowIsMissingOrEmpty() {
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: nil, displays: [plainDisplay()]))
        let empty = ScreenRect(x: 1200, y: 880, width: 0, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: empty, displays: [plainDisplay()]))
    }

    func testHiddenWhenTheButtonIsOffEveryScreen() {
        let button = ScreenRect(x: -400, y: 880, width: 24, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: button, displays: [plainDisplay()]))
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: button, displays: []))
    }

    func testHiddenWhenTheButtonIsOutsideTheMenuBarBand() {
        let dropped = ScreenRect(x: 1200, y: 400, width: 24, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: dropped, displays: [plainDisplay()]))
    }

    func testAutoHiddenMenuBarHasNoBand() {
        var display = plainDisplay()
        display.visibleFrame = display.frame
        XCTAssertTrue(StatusItemAnchor.menuBarBand(display).isEmpty)
        let button = ScreenRect(x: 1200, y: 880, width: 24, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: button, displays: [display]))
    }

    func testNotchHidesOnlyTheGap() {
        let display = notchedDisplay()
        let inNotch = ScreenRect(x: 700, y: 950, width: 24, height: 22)
        let besideNotch = ScreenRect(x: 40, y: 950, width: 24, height: 22)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: inNotch, displays: [display]))
        XCTAssertFalse(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: besideNotch, displays: [display]))
        XCTAssertNil(StatusItemAnchor.notch(plainDisplay()))
    }

    func testTopInsetWithoutANotchGapCoversThatStrip() {
        var display = plainDisplay()
        display.topSafeInset = 12
        let covered = ScreenRect(x: 40, y: 892, width: 24, height: 10)
        XCTAssertTrue(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: covered, displays: [display]))
        let below = ScreenRect(x: 40, y: 860, width: 24, height: 20)
        XCTAssertFalse(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: below, displays: [display]))
    }

    func testIconOnASecondDisplayCanAnchorTheTip() {
        let main = notchedDisplay()
        var second = plainDisplay()
        second.frame = ScreenRect(x: 1512, y: 0, width: 1440, height: 900)
        second.visibleFrame = ScreenRect(x: 1512, y: 0, width: 1440, height: 876)
        let button = ScreenRect(x: 2800, y: 878, width: 24, height: 20)
        XCTAssertFalse(StatusItemAnchor.isHidden(statusItemVisible: true, buttonFrame: button, displays: [main, second]))
    }

    private func plainDisplay() -> MenuBarDisplay {
        MenuBarDisplay(
            frame: ScreenRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 1440, height: 875),
            topSafeInset: 0,
            auxiliaryTopLeft: nil,
            auxiliaryTopRight: nil
        )
    }

    private func notchedDisplay() -> MenuBarDisplay {
        let menuBar: Double = 37
        let height: Double = 982
        let bandY = height - menuBar
        return MenuBarDisplay(
            frame: ScreenRect(x: 0, y: 0, width: 1512, height: height),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 1512, height: bandY),
            topSafeInset: menuBar,
            auxiliaryTopLeft: ScreenRect(x: 0, y: bandY, width: 560, height: menuBar),
            auxiliaryTopRight: ScreenRect(x: 952, y: bandY, width: 560, height: menuBar)
        )
    }
}
