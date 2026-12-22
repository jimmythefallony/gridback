import XCTest
import GridBackCore

final class SettingsTabsTests: XCTestCase {
    func testTabsAreGeneralOpeningLayoutAndHelp() {
        XCTAssertEqual(SettingsTab.allCases.map(\.title), ["General", "Opening", "Layout", "Help"])
        XCTAssertEqual(SettingsTab.allCases.map(\.symbolName), [
            "gearshape", "arrow.up.forward.app", "square.grid.2x2", "questionmark.circle"
        ])
        XCTAssertEqual(SettingsTab.allCases.map(\.accessibilityIdentifier), [
            "settingsTab.general",
            "settingsTab.opening",
            "settingsTab.layout",
            "settingsTab.help"
        ])
    }

    func testRevealKeepsTheCurrentTabWhenNothingIsNamed() {
        for current in SettingsTab.allCases {
            for sectionID in [nil, "", "   "] as [String?] {
                let destination = SettingsReveal.destination(sectionID: sectionID, current: current)
                XCTAssertEqual(destination.tab, current)
                XCTAssertNil(destination.sectionID)
            }
        }
        let unknown = SettingsReveal.destination(sectionID: "not-a-section", current: .layout)
        XCTAssertEqual(unknown.tab, .layout)
        XCTAssertNil(unknown.sectionID)
    }

    func testRevealOpensTheTabThatHoldsTheSection() {
        let cases: [(String, SettingsTab)] = [
            (SettingsSectionID.loginItem, .general),
            (SettingsSectionID.folderHaptic, .general),
            ("general", .general),
            (SettingsSectionID.shortcut, .opening),
            (SettingsSectionID.hotCorner, .opening),
            (SettingsSectionID.hotCornerConflict, .opening),
            (SettingsSectionID.trackpadPinch, .opening),
            (SettingsSectionID.trackpadPinchNote, .opening),
            (SettingsSectionID.layoutFileHeading, .layout),
            (SettingsSectionID.layoutFileNote, .layout),
            (SettingsSectionID.exportLayout, .layout),
            (SettingsSectionID.restoreLayout, .layout),
            (SettingsSectionID.launchpadImport, .layout),
            (SettingsSectionID.wallpaperFolder, .layout),
            (SettingsSectionID.howTo, .help),
            (SettingsSectionID.howToShortcut, .help),
            ("howToLine.3", .help),
            (SettingsSectionID.version, .help)
        ]
        for (sectionID, tab) in cases {
            let destination = SettingsReveal.destination(sectionID: sectionID, current: .general)
            XCTAssertEqual(destination.tab, tab, sectionID)
            XCTAssertEqual(destination.sectionID, sectionID, sectionID)
            XCTAssertEqual(SettingsTab.tab(forSectionID: sectionID), tab, sectionID)
        }
        let trimmed = SettingsReveal.destination(sectionID: "  howToUse  ", current: .opening)
        XCTAssertEqual(trimmed.tab, .help)
        XCTAssertEqual(trimmed.sectionID, "howToUse")
    }

    func testSystemSettingsPanesTryThePaneThenTheFallback() {
        XCTAssertEqual(SystemSettingsLink.fallbackURLString, "x-apple.systempreferences:")
        XCTAssertEqual(SystemSettingsLink.openButtonTitle, "Open System Settings…")
        let expected: [(SystemSettingsPane, String, String)] = [
            (
                .keyboard,
                "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
                "Open Keyboard in System Settings"
            ),
            (
                .desktopAndDock,
                "x-apple.systempreferences:com.apple.Desktop-Settings.extension",
                "Open Desktop and Dock in System Settings"
            ),
            (
                .trackpad,
                "x-apple.systempreferences:com.apple.Trackpad-Settings.extension",
                "Open Trackpad in System Settings"
            )
        ]
        for (pane, urlString, label) in expected {
            XCTAssertEqual(pane.urlString, urlString)
            XCTAssertEqual(pane.accessibilityLabel, label)
            XCTAssertEqual(SystemSettingsLink.candidateURLStrings(for: pane), [
                urlString, SystemSettingsLink.fallbackURLString
            ])
            let urls = SystemSettingsLink.candidateURLs(for: pane)
            XCTAssertEqual(urls.map(\.absoluteString), [
                urlString, SystemSettingsLink.fallbackURLString
            ])
            XCTAssertEqual(
                SystemSettingsLink.urlToOpen(for: pane, canOpen: { $0.absoluteString == urlString })?.absoluteString,
                urlString
            )
            XCTAssertEqual(
                SystemSettingsLink.urlToOpen(for: pane, canOpen: { $0.absoluteString == SystemSettingsLink.fallbackURLString })?.absoluteString,
                SystemSettingsLink.fallbackURLString
            )
            XCTAssertNil(SystemSettingsLink.urlToOpen(for: pane, canOpen: { _ in false }))
        }
    }

    func testShortcutCopyNamesBareFunctionKeys() {
        XCTAssertEqual(
            ShortcutNotices.settingsHint,
            "Default is Control-Option-G. Use F1\u{2013}F12 on its own, or combine any key with Control, Option, or Command."
        )
        XCTAssertEqual(
            ShortcutRejection.needsModifier.settingsMessage,
            "Use F1\u{2013}F12 on its own, or include Control, Option, or Command."
        )
        XCTAssertEqual(
            ShortcutRejection.modifierKeyOnly.settingsMessage,
            "Press F1\u{2013}F12, or a letter or number with Control, Option, or Command."
        )
    }
}
