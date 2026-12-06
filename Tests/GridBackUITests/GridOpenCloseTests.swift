import GridBackCore
import XCTest

/// Opens the grid from the menu bar and closes it with Escape.
final class GridOpenCloseTests: XCTestCase {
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

    func testGridOpensFromTheMenuAndEscapeClosesIt() throws {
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
                launchpadImportAsked: true
            )
        )
        let stateFile = temporary.appendingPathComponent("state.json")
        try seeded.write(to: stateFile)

        let app = XCUIApplication()
        self.app = app
        app.launchEnvironment = [StateDirectory.overrideEnvironmentKey: temporary.path]
        app.launch()

        let icon = app.statusItems["GridBack"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "The menu bar icon did not appear.")
        icon.click()

        let open = app.menuItems["Open GridBack"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "Open GridBack was not in the menu.")
        open.click()

        let grid = app.descendants(matching: .any)["grid"]
        XCTAssertTrue(
            grid.waitForExistence(timeout: 15),
            "The grid did not appear. Looked for accessibility identifier grid."
        )

        let tile = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile."))
            .firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 30), "The grid did not show an app tile.")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(grid.waitForNonExistence(timeout: 5), "The grid stayed open after Escape.")

        let after = try snapshot(realDirectory)
        XCTAssertEqual(before, after, "The saved layout changed.")
        let written = try Data(contentsOf: stateFile)
        XCTAssertNotEqual(written, seeded, "The temporary layout was not updated.")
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
