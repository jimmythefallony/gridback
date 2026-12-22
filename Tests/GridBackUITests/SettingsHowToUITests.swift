import GridBackCore
import XCTest

/// Opens Settings, scrolls to How to use GridBack, and checks the shortcut line.
final class SettingsHowToUITests: XCTestCase {
    private var app: XCUIApplication?
    private var temporaryDirectory: URL?

    override func tearDown() {
        app?.terminate()
        app = nil
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
        super.tearDown()
    }

    func testHowToSectionShowsTheShortcutAndKeepsTheVersionLine() throws {
        continueAfterFailure = false
        let realDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GridBack", isDirectory: true)
        let before = try snapshot(realDirectory)

        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        temporaryDirectory = temporary
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let seededShortcut = ShortcutChord(
            keyCode: 15,
            carbonModifiers: ShortcutChord.commandModifier,
            keyLabel: "R"
        )
        let seeded = try JSONEncoder().encode(
            PersistedState(
                layout: Layout(pages: [] as [[String]], metrics: .classic),
                shortcut: seededShortcut,
                launchpadImportAsked: true,
                firstRunHintShown: true
            )
        )
        try seeded.write(to: temporary.appendingPathComponent("state.json"))

        let app = XCUIApplication()
        self.app = app
        app.launchEnvironment = [StateDirectory.overrideEnvironmentKey: temporary.path]
        // Debug builds turn on every optional Settings notice, so the how-to section starts below the fold.
        app.launchArguments = ["-GridBackShowAllSettingsNotices", "YES"]
        app.launch()

        let icon = app.statusItems["GridBack"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "The menu bar icon did not appear.")
        icon.click()

        let settingsItem = app.menuItems["Settings…"]
        XCTAssertTrue(settingsItem.waitForExistence(timeout: 5), "Settings was not in the menu.")
        settingsItem.click()

        let settings = app.descendants(matching: .any)["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "Settings did not open.")

        selectSettingsTab("Help", in: app)

        let version = app.descendants(matching: .any)[SettingsFrame.versionID]
        XCTAssertTrue(version.waitForExistence(timeout: 5), "The version line is missing.")
        XCTAssertTrue(
            versionWords(version).contains("Version"),
            "The version line did not say which version this is. It read:\n\(versionWords(version))"
        )

        let scroller = app.descendants(matching: .any)[SettingsFrame.scrollID]
        _ = scroller.waitForExistence(timeout: 5)

        let section = app.descendants(matching: .any)[HowToUseGridBack.sectionID]
        reveal(section, in: scroller)
        XCTAssertEqual(section.label, HowToUseGridBack.heading)

        let shortcutLine = app.descendants(matching: .any)[HowToUseGridBack.shortcutLineID]
        reveal(shortcutLine, in: scroller)
        XCTAssertTrue(
            elementWords(shortcutLine).contains(seededShortcut.spokenString),
            "The first line should name \(seededShortcut.spokenString). It read:\n\(elementWords(shortcutLine))"
        )

        selectSettingsTab("Opening", in: app)
        let openingScroller = app.descendants(matching: .any)[SettingsFrame.scrollID]
        let reset = app.buttons["Reset to Default"]
        reveal(reset, in: openingScroller)
        reset.click()

        selectSettingsTab("Help", in: app)
        let helpScroller = app.descendants(matching: .any)[SettingsFrame.scrollID]
        reveal(shortcutLine, in: helpScroller)
        let spokenDefault = ShortcutChord.default.spokenString
        let updated = expectation(for: NSPredicate { _, _ in
            self.elementWords(shortcutLine).contains(spokenDefault)
        }, evaluatedWith: shortcutLine)
        let result = XCTWaiter().wait(for: [updated], timeout: 5)
        XCTAssertEqual(
            result,
            .completed,
            "The first line did not update to \(spokenDefault). It read:\n\(elementWords(shortcutLine))"
        )

        XCTAssertTrue(version.exists, "The version line disappeared.")
        let after = try snapshot(realDirectory)
        XCTAssertEqual(before, after, "The saved layout changed.")
    }

    func testMenuOpensSettingsOnTheHowToSection() throws {
        continueAfterFailure = false
        let realDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GridBack", isDirectory: true)
        let before = try snapshot(realDirectory)

        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        temporaryDirectory = temporary
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let seeded = try JSONEncoder().encode(
            PersistedState(
                layout: Layout(pages: [] as [[String]], metrics: .classic),
                shortcut: .default,
                launchpadImportAsked: true,
                firstRunHintShown: true
            )
        )
        try seeded.write(to: temporary.appendingPathComponent("state.json"))

        let app = XCUIApplication()
        self.app = app
        app.launchEnvironment = [StateDirectory.overrideEnvironmentKey: temporary.path]
        app.launchArguments = ["-GridBackShowAllSettingsNotices", "YES"]
        app.launch()

        chooseHowTo(in: app)
        let section = app.descendants(matching: .any)[HowToUseGridBack.sectionID]
        XCTAssertTrue(section.waitForExistence(timeout: 10), "Settings did not open on How to use GridBack.")
        waitUntilHittable(section)

        selectSettingsTab("Opening", in: app)
        let shortcut = app.descendants(matching: .any)["shortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 5), "Opening did not show the shortcut.")
        XCTAssertFalse(
            section.isHittable,
            "The how-to section was still on screen after switching to Opening."
        )

        chooseHowTo(in: app)
        waitUntilHittable(section)

        let after = try snapshot(realDirectory)
        XCTAssertEqual(before, after, "The saved layout changed.")
    }

    /// Toolbar tabs are buttons, radio buttons, or tabs depending on the system style.
    private func selectSettingsTab(_ title: String, in app: XCUIApplication) {
        let toolbarButton = app.toolbars.buttons[title]
        if toolbarButton.waitForExistence(timeout: 5) {
            toolbarButton.click()
            return
        }
        let radio = app.radioButtons[title]
        if radio.waitForExistence(timeout: 1) {
            radio.click()
            return
        }
        let tab = app.tabs[title]
        if tab.waitForExistence(timeout: 1) {
            tab.click()
            return
        }
        let button = app.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 1), "Settings tab \(title) was not found.")
        button.click()
    }

    private func chooseHowTo(in app: XCUIApplication) {
        let icon = app.statusItems["GridBack"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "The menu bar icon did not appear.")
        icon.click()
        let item = app.menuItems["How to use GridBack…"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "How to use GridBack was not in the menu.")
        item.click()
    }

    private func waitUntilHittable(_ element: XCUIElement) {
        let visible = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: element)
        let result = XCTWaiter().wait(for: [visible], timeout: 5)
        XCTAssertEqual(result, .completed, "\(element.identifier) was not visible.")
    }

    /// A line can keep its words on the label, the value, or a child.
    private func elementWords(_ element: XCUIElement) -> String {
        var words = [element.label]
        if let value = element.value as? String {
            words.append(value)
        }
        words.append(contentsOf: element.staticTexts.allElementsBoundByIndex.map(\.label))
        words.append(contentsOf: element.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label))
        return words.joined(separator: "\n")
    }

    private func versionWords(_ element: XCUIElement) -> String {
        elementWords(element)
    }

    /// Scrolls until the element with this accessibility identifier is on screen.
    private func reveal(_ element: XCUIElement, in scroller: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing \(element.identifier).")
        if element.isHittable { return }
        guard scroller.exists else {
            XCTAssertTrue(element.isHittable, "Could not scroll \(element.identifier) into view.")
            return
        }
        for delta in [CGFloat(-320), CGFloat(320)] {
            for _ in 0..<12 {
                if element.isHittable { return }
                scroller.scroll(byDeltaX: 0, deltaY: delta)
            }
        }
        XCTAssertTrue(element.isHittable, "Could not scroll \(element.identifier) into view.")
    }

    private struct DirectorySnapshot: Equatable {
        var exists: Bool
        var files: [String: Data]
    }

    private func snapshot(_ directory: URL) throws -> DirectorySnapshot {
        var isDirectory = ObjCBool(false)
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) else {
            return DirectorySnapshot(exists: false, files: [:])
        }
        XCTAssertTrue(isDirectory.boolValue, "Expected a directory.")
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var files: [String: Data] = [:]
        for url in urls {
            files[url.lastPathComponent] = try Data(contentsOf: url)
        }
        return DirectorySnapshot(exists: true, files: files)
    }
}
