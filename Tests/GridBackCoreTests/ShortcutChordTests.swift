import XCTest
import GridBackCore

final class ShortcutChordTests: XCTestCase {
    private let bareF4 = ShortcutChord(
        keyCode: ShortcutChord.f4KeyCode,
        carbonModifiers: 0,
        keyLabel: "F4"
    )

    func testBareF4IsAcceptedAndShownAsF4() {
        XCTAssertEqual(ShortcutChord.f4KeyCode, 118)
        XCTAssertNil(bareF4.rejection())
        XCTAssertTrue(bareF4.isBareF4)
        XCTAssertEqual(bareF4.displayString, "F4")
        XCTAssertEqual(bareF4.spokenString, "F4")
        XCTAssertEqual(ShortcutFormatting.label(forKeyCode: 118, characters: ""), "F4")
        XCTAssertEqual(
            HowToUseGridBack.lines(shortcut: bareF4)[0].text,
            "Press F4 to open or close the grid."
        )
    }

    func testBareF4DoesNotConflictWithVoiceOver() {
        XCTAssertFalse(bareF4.usesControlAndOption)
        XCTAssertNil(
            ShortcutNotices.voiceOverNote(
                voiceOverEnabled: true,
                usesControlAndOption: bareF4.usesControlAndOption
            )
        )
        XCTAssertEqual(
            FirstRunHint.variant(
                registrationStatus: ShortcutNotices.registered,
                voiceOverEnabled: true,
                usesControlAndOption: bareF4.usesControlAndOption
            ),
            .welcome
        )
        let tip = FirstRunHint.content(variant: .welcome, shortcutDisplay: bareF4.displayString)
        XCTAssertEqual(
            tip.message,
            "Press F4 now to check it works. If nothing happens, choose another shortcut."
        )
        let menu = ShortcutNotices.decide(
            display: bareF4.displayString,
            registrationStatus: ShortcutNotices.registered,
            voiceOverEnabled: true,
            usesControlAndOption: bareF4.usesControlAndOption
        )
        XCTAssertEqual(menu.menuTitle, "Shortcut: F4")
        XCTAssertEqual(menu.menuNotice, .none)
        XCTAssertNil(menu.voiceOverNote)
    }

    func testBareF4NoteShowsOnlyForBareF4() {
        XCTAssertEqual(
            ShortcutNotices.bareF4Note(for: bareF4),
            "If F4 opens Spotlight on your MacBook, press Fn + F4, or turn on “Use F1, F2, etc. keys as standard function keys” in System Settings."
        )
        XCTAssertNil(ShortcutNotices.bareF4Note(for: .default))
        XCTAssertNil(
            ShortcutNotices.bareF4Note(
                for: ShortcutChord(
                    keyCode: ShortcutChord.f4KeyCode,
                    carbonModifiers: ShortcutChord.commandModifier,
                    keyLabel: "F4"
                )
            )
        )
    }

    func testBareFunctionKeysAreAcceptedAndBareLettersAreNot() {
        XCTAssertNil(
            ShortcutChord(keyCode: 122, carbonModifiers: 0, keyLabel: "F1").rejection()
        )
        XCTAssertEqual(
            ShortcutChord(keyCode: 5, carbonModifiers: 0, keyLabel: "G").rejection(),
            .needsModifier
        )
        XCTAssertEqual(
            ShortcutChord(keyCode: 18, carbonModifiers: 0, keyLabel: "1").rejection(),
            .needsModifier
        )
        XCTAssertEqual(
            ShortcutChord(keyCode: 43, carbonModifiers: 0, keyLabel: ",").rejection(),
            .needsModifier
        )
        XCTAssertNil(
            ShortcutChord(
                keyCode: 5,
                carbonModifiers: ShortcutChord.controlModifier,
                keyLabel: "G"
            ).rejection()
        )
    }

    func testBareF4SurvivesSaveAndLoad() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-f4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        let store = PersistenceStore(directoryURL: directory)
        let state = PersistedState(
            layout: Layout(pages: [["com.apple.Safari"]], metrics: .classic),
            shortcut: bareF4
        )
        try store.save(state)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.shortcut, bareF4)
        XCTAssertEqual(loaded.shortcut.displayString, "F4")
        XCTAssertNil(loaded.shortcut.rejection())
        XCTAssertEqual(loaded.shortcut.carbonModifiers, 0)
        XCTAssertEqual(loaded.shortcut.keyCode, 118)
    }
}
