import XCTest
import GridBackCore

final class SettingsHowToTests: XCTestCase {
    func testHeadingAndTheSixLines() {
        let lines = HowToUseGridBack.lines(shortcut: .default)
        XCTAssertEqual(HowToUseGridBack.heading, "How to use GridBack")
        XCTAssertEqual(HowToUseGridBack.sectionID, "howToUse")
        XCTAssertEqual(HowToUseGridBack.shortcutLineID, "howToShortcut")
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines[0].text, "Press ⌃⌥G to open or close the grid.")
        XCTAssertEqual(lines[0].accessibilityLabel, "Press Control-Option-G to open or close the grid.")
        XCTAssertEqual(lines[1].text, "Type to search for an app. Press Return to open the one that's selected.")
        XCTAssertEqual(lines[2].text, "Press Escape, or click an empty part of the grid, to close it.")
        XCTAssertEqual(lines[3].text, "To make a folder, drag an app onto another and rest until the folder shape turns bold.")
        XCTAssertEqual(lines[4].text, "Swipe left or right with two fingers, or press the arrow keys, to change pages.")
        XCTAssertEqual(lines[5].text, "To quit GridBack, press ⌘Q twice.")
        XCTAssertEqual(lines[5].accessibilityLabel, "To quit GridBack, press Command-Q twice.")
        for line in lines.dropFirst().dropLast() {
            XCTAssertEqual(line.accessibilityLabel, line.text)
        }
    }

    func testShortcutLineFollowsTheChordAndSpeaksWords() {
        let chord = ShortcutChord(
            keyCode: 15,
            carbonModifiers: ShortcutChord.commandModifier | ShortcutChord.shiftModifier,
            keyLabel: "R"
        )
        XCTAssertEqual(chord.displayString, "⇧⌘R")
        XCTAssertEqual(chord.spokenString, "Shift-Command-R")

        let line = HowToUseGridBack.lines(shortcut: chord)[0]
        XCTAssertEqual(line.text, "Press ⇧⌘R to open or close the grid.")
        XCTAssertEqual(line.accessibilityLabel, "Press Shift-Command-R to open or close the grid.")
        for symbol in ["⌃", "⌥", "⇧", "⌘"] {
            XCTAssertFalse(line.accessibilityLabel.contains(symbol))
            XCTAssertFalse(HowToUseGridBack.lines(shortcut: .default)[5].accessibilityLabel.contains(symbol))
        }
    }

    func testSpokenModifiersFollowTheSymbolOrder() {
        let modifiers = ShortcutChord.controlModifier
            | ShortcutChord.optionModifier
            | ShortcutChord.shiftModifier
            | ShortcutChord.commandModifier
        XCTAssertEqual(
            ShortcutFormatting.display(modifiers: modifiers, keyLabel: "G"),
            "⌃⌥⇧⌘G"
        )
        XCTAssertEqual(
            ShortcutFormatting.spoken(modifiers: modifiers, keyLabel: "G"),
            "Control-Option-Shift-Command-G"
        )
        XCTAssertEqual(ShortcutFormatting.spoken(modifiers: 0, keyLabel: "  "), "?")
        XCTAssertEqual(
            ShortcutFormatting.spoken(modifiers: ShortcutChord.commandModifier, keyLabel: "Q"),
            "Command-Q"
        )
    }

    func testTallScreenKeepsThePreferredHeight() {
        XCTAssertEqual(SettingsFrame.contentWidth, 540)
        XCTAssertEqual(SettingsFrame.preferredContentHeight, 640)
        XCTAssertEqual(
            SettingsFrame.contentHeight(usableHeight: 1400, titleBarHeight: 28),
            640
        )
        XCTAssertEqual(
            SettingsFrame.contentHeight(usableHeight: 1400, titleBarHeight: 78, preferred: 280),
            280
        )
    }

    func testShortScreenLeavesRoomForTheTitleBarAndMargin() {
        let usable = 500.0
        let titleBar = 78.0
        let content = SettingsFrame.contentHeight(
            usableHeight: usable,
            titleBarHeight: titleBar,
            preferred: 640
        )
        XCTAssertEqual(content, usable - titleBar - SettingsFrame.screenMargin)
        XCTAssertLessThanOrEqual(content + titleBar + SettingsFrame.screenMargin, usable)
        XCTAssertLessThan(content, 640)
    }

    func testContentHeightIsNeverTallerThanTheScreenOrThePreferredSize() {
        let cases: [(usable: Double, titleBar: Double)] = [
            (2000, 28),
            (780, 28),
            (500, 30),
            (40, 28),
            (10, 0)
        ]
        for sample in cases {
            let content = SettingsFrame.contentHeight(
                usableHeight: sample.usable,
                titleBarHeight: sample.titleBar
            )
            XCTAssertGreaterThanOrEqual(content, 0)
            XCTAssertLessThanOrEqual(content, SettingsFrame.preferredContentHeight)
            XCTAssertLessThanOrEqual(content + sample.titleBar, max(sample.usable, sample.titleBar))
            let fitted = SettingsFrame.contentHeight(
                usableHeight: sample.usable,
                titleBarHeight: sample.titleBar,
                preferred: 280
            )
            XCTAssertLessThanOrEqual(fitted, 280)
            XCTAssertLessThanOrEqual(fitted, content)
        }
    }

    #if DEBUG
    func testAllNoticesPreviewMatchesTheRealSentences() {
        XCTAssertEqual(SettingsNoticesPreview.launchArgument, "-GridBackShowAllSettingsNotices")
        XCTAssertFalse(SettingsNoticesPreview.isEnabled(arguments: ["GridBack"]))
        XCTAssertFalse(SettingsNoticesPreview.isEnabled(arguments: [
            "-GridBackShowAllSettingsNotices", "NO"
        ]))
        XCTAssertTrue(SettingsNoticesPreview.isEnabled(arguments: [
            "-GridBackShowAllSettingsNotices YES"
        ]))
        XCTAssertTrue(SettingsNoticesPreview.isEnabled(arguments: [
            "-GridBackShowAllSettingsNotices", "YES"
        ]))
        XCTAssertTrue(SettingsNoticesPreview.isEnabled(arguments: [
            "-GridBackShowAllSettingsNotices"
        ]))

        let sample = SettingsNoticesPreview.sample
        XCTAssertEqual(
            sample.hotkeyFailure,
            "Couldn't set up ⌃⌥G. Choose another shortcut."
        )
        XCTAssertEqual(
            sample.voiceOverNote,
            "Control-Option is used by VoiceOver. You may want to choose another shortcut."
        )
        XCTAssertEqual(sample.launchpadReason, "No old Launchpad layout was found on this Mac.")
        XCTAssertEqual(sample.folderPlace, "In your Downloads folder")
        XCTAssertEqual(sample.folderStatus, "Not allowed")
        XCTAssertFalse(sample.folderDetail.isEmpty)
        XCTAssertFalse(sample.folderHint.isEmpty)
        XCTAssertEqual(sample.quitNote, "Press ⌘Q again to quit GridBack")
    }
    #endif
}
