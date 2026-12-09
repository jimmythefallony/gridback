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
        let content = FirstRunHint.content(shortcutDisplay: "⌘R")
        XCTAssertEqual(content.title, "Open GridBack anytime")
        XCTAssertEqual(
            content.message,
            "Press ⌘R now to check it works. If nothing happens, choose another shortcut."
        )
        XCTAssertEqual(content.footnote, "Closes by itself when you press the shortcut.")
        XCTAssertEqual(content.changeButton, "Change…")
        XCTAssertEqual(content.doneButton, "Done")
        XCTAssertFalse(content.message.contains("⌃⌥G"))
    }

    func testCopyNamesTheCurrentShortcutWhenThatIsTheDefault() {
        let display = ShortcutChord.default.displayString
        let content = FirstRunHint.content(shortcutDisplay: display)
        XCTAssertEqual(
            content.message,
            "Press \(display) now to check it works. If nothing happens, choose another shortcut."
        )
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
        XCTAssertEqual(try XCTUnwrap(store.load()).firstRunHintShown, false)

        var shown = pending
        shown.firstRunHintShown = true
        try store.save(shown)
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.firstRunHintShown, true)
        XCTAssertEqual(saved.repaired().firstRunHintShown, true)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.stateURL)) as? [String: Any])
        XCTAssertEqual(json[PersistedState.firstRunHintShownKey] as? Bool, true)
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
    }
    #endif
}
