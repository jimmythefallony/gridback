import XCTest
@testable import GridBackCore

final class LayoutFileTests: XCTestCase {
    func testRoundTripKeepsPagesFoldersOrderAndNames() throws {
        let layout = sampleLayout()
        let installed = sampleApps()
        let document = LayoutFile.capture(layout: layout, apps: installed)
        let data = try LayoutFile.encode(document)
        let decoded = try LayoutFile.decode(data)
        XCTAssertEqual(decoded, document)
        XCTAssertEqual(decoded.format, "gridback-layout")
        XCTAssertEqual(decoded.version, 1)

        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"format\" : \"gridback-layout\""))
        XCTAssertFalse(text.contains("shortcut"))
        XCTAssertFalse(text.contains("askedLocations"))
        XCTAssertFalse(text.contains("\"path\""))

        let restored = try LayoutFile.restore(data, installed: installed, metrics: .classic)
        XCTAssertEqual(restored.layout.pages, layout.pages)
        XCTAssertEqual(restored.layout.folders, layout.folders)
        XCTAssertEqual(restored.layout.metrics, .classic)
        XCTAssertEqual(restored.restoredAppCount, 5)
        XCTAssertEqual(restored.missingAppNames, [])
        XCTAssertEqual(restored.title, "Layout restored")
        XCTAssertEqual(restored.detail, "5 apps restored.")
        XCTAssertEqual(restored.layout.folders.map(\.name), ["Café"])
    }

    func testPathOnlyAppRoundTripsAndAMissingCatalogNameUsesTheBundleIdentifier() throws {
        let path = "/Applications/Local.app"
        let local = AppRecord(bundleIdentifier: nil, bundlePath: path, displayName: "Local")
        let layout = Layout(
            pages: [[.app(path), .app("com.example.orphan")]],
            metrics: .classic
        )
        let document = LayoutFile.capture(layout: layout, apps: [local])
        XCTAssertEqual(
            document.pages,
            [[
                .app(LayoutFileApp(bundleIdentifier: nil, name: "Local", path: path)),
                .app(LayoutFileApp(bundleIdentifier: "com.example.orphan", name: "com.example.orphan", path: nil))
            ]]
        )
        let data = try LayoutFile.encode(document)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(path))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\\/"))

        let restored = try LayoutFile.restore(data, installed: [local], metrics: .classic)
        XCTAssertEqual(restored.layout.pages, [[.app(path)]])
        XCTAssertEqual(restored.restoredAppCount, 1)
        XCTAssertEqual(restored.missingAppNames, ["com.example.orphan"])
        XCTAssertEqual(restored.detail, "1 app restored. com.example.orphan isn't on this Mac.")
    }

    func testRestoreKeepsAFolderWhenSomeAppsAreMissingAndDropsAnEmptyOne() throws {
        let partial = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[
                {"bundleIdentifier": "com.apple.Safari", "name": "Safari"},
                {"folder": "folder.work"},
                {"folder": "folder.gone"}
              ]],
              "folders": [
                {
                  "id": "folder.work",
                  "name": "Work",
                  "apps": [
                    {"bundleIdentifier": "com.apple.Mail", "name": "Mail"},
                    {"bundleIdentifier": "com.missing.notes", "name": "Notes"},
                    {"bundleIdentifier": "com.apple.Calendar", "name": "Calendar"}
                  ]
                },
                {
                  "id": "folder.gone",
                  "name": "Gone",
                  "apps": [
                    {"bundleIdentifier": "com.missing.one", "name": "One"},
                    {"bundleIdentifier": "com.missing.two", "name": "Two"}
                  ]
                }
              ]
            }
            """,
            installed: ["Safari", "Mail", "Calendar"].map { installed($0, "com.apple.\($0)") }
        )
        XCTAssertEqual(
            partial.layout.pages,
            [[.app("com.apple.Safari"), .folder("folder.work")]]
        )
        XCTAssertEqual(partial.layout.folders.map(\.name), ["Work"])
        XCTAssertEqual(partial.layout.folders.first?.appIDs, ["com.apple.Mail", "com.apple.Calendar"])
        XCTAssertEqual(partial.restoredAppCount, 3)
        XCTAssertEqual(partial.missingAppNames, ["Notes", "One", "Two"])
        XCTAssertEqual(
            partial.detail,
            "3 apps restored. These apps aren't on this Mac: Notes, One, and Two."
        )
    }

    func testRestoreReportsOneMissingAppAndKeepsAOneAppFolder() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[
                {"folder": "folder.only"},
                {"bundleIdentifier": "com.missing.sketch", "name": "Sketch"}
              ]],
              "folders": [{
                "id": "folder.only",
                "name": "Only",
                "apps": [{"bundleIdentifier": "com.apple.Mail", "name": "Mail"}]
              }]
            }
            """,
            installed: [installed("Mail", "com.apple.Mail")]
        )
        XCTAssertEqual(result.layout.pages, [[.folder("folder.only")]])
        XCTAssertEqual(result.layout.folders, [AppFolder(id: "folder.only", name: "Only", appIDs: ["com.apple.Mail"])])
        XCTAssertEqual(result.restoredAppCount, 1)
        XCTAssertEqual(result.missingAppNames, ["Sketch"])
        XCTAssertEqual(result.detail, "1 app restored. Sketch isn't on this Mac.")
    }

    func testRestoreDisambiguatesMissingAppsThatShareAName() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[
                {"bundleIdentifier": "com.helper.a", "name": "Helper"},
                {"bundleIdentifier": "com.helper.b", "name": "Helper"},
                {"name": "Nameless", "bundleIdentifier": null}
              ]]
            }
            """,
            installed: []
        )
        XCTAssertEqual(result.restoredAppCount, 0)
        XCTAssertTrue(result.layout.pages.isEmpty)
        XCTAssertEqual(result.missingAppNames, [
            "Helper (com.helper.a)",
            "Helper (com.helper.b)",
            "Nameless"
        ])
        XCTAssertEqual(
            result.detail,
            "These apps aren't on this Mac: Helper (com.helper.a), Helper (com.helper.b), and Nameless."
        )
    }

    func testRestoreMatchesAUniqueNameWhenTheBundleIdentifierChanged() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[
                {"bundleIdentifier": "com.old.calendar", "name": "Calendar"},
                {"bundleIdentifier": "com.old.mail", "name": "mail"}
              ]]
            }
            """,
            installed: [
                installed("Calendar", "com.new.calendar"),
                installed("Mail", "com.apple.Mail")
            ]
        )
        XCTAssertEqual(result.layout.orderedIDs, ["com.new.calendar", "com.apple.Mail"])
        XCTAssertEqual(result.missingAppNames, ["mail"])
        XCTAssertEqual(result.restoredAppCount, 1)
        XCTAssertEqual(
            result.detail,
            "1 app restored. mail isn't on this Mac. Other apps on this Mac stay in the grid."
        )
    }

    func testRestoreDoesNotMatchAnAmbiguousName() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[{"bundleIdentifier": "com.missing.helper", "name": "Helper"}]]
            }
            """,
            installed: [
                installed("Helper", "com.helper.a"),
                installed("Helper", "com.helper.b")
            ]
        )
        XCTAssertEqual(result.restoredAppCount, 0)
        XCTAssertEqual(result.missingAppNames, ["Helper"])
        XCTAssertEqual(Set(result.layout.orderedIDs), ["com.helper.a", "com.helper.b"])
        XCTAssertFalse(result.layout.orderedIDs.isEmpty)
        XCTAssertEqual(
            result.detail,
            "Helper isn't on this Mac. Other apps on this Mac stay in the grid."
        )
    }

    func testExtraInstalledAppsAppendWithoutFillingAnEarlierShortPage() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [
                [{"bundleIdentifier": "com.apple.Safari", "name": "Safari"}],
                [
                  {"bundleIdentifier": "com.apple.Mail", "name": "Mail"},
                  {"folder": "folder.work"}
                ]
              ],
              "folders": [{
                "id": "folder.work",
                "name": "Work",
                "apps": [{"bundleIdentifier": "com.apple.Notes", "name": "Notes"}]
              }]
            }
            """,
            installed: [
                installed("zeta", "com.example.zeta"),
                installed("Safari", "com.apple.Safari"),
                installed("Alpha", "com.example.alpha"),
                installed("Mail", "com.apple.Mail"),
                installed("Notes", "com.apple.Notes")
            ],
            metrics: GridMetrics(columns: 3, rows: 1)
        )
        XCTAssertEqual(
            result.layout.pages,
            [
                [.app("com.apple.Safari")],
                [.app("com.apple.Mail"), .folder("folder.work"), .app("com.example.alpha")],
                [.app("com.example.zeta")]
            ]
        )
        XCTAssertEqual(result.layout.folders.first?.appIDs, ["com.apple.Notes"])
        XCTAssertEqual(result.restoredAppCount, 3)
        XCTAssertEqual(result.missingAppNames, [])
        XCTAssertEqual(result.detail, "3 apps restored. Other apps on this Mac stay in the grid.")
    }

    func testEmptyFileKeepsInstalledAppsInNameOrder() throws {
        let result = try restore(
            """
            {"format": "gridback-layout", "version": 1, "pages": [], "folders": []}
            """,
            installed: [
                installed("zeta", "com.example.zeta"),
                installed("Alpha", "com.example.alpha")
            ]
        )
        XCTAssertEqual(result.layout.orderedIDs, ["com.example.alpha", "com.example.zeta"])
        XCTAssertEqual(result.restoredAppCount, 0)
        XCTAssertEqual(
            result.detail,
            "No apps from this file are on this Mac. Other apps on this Mac stay in the grid."
        )
    }

    func testRestoreSpillsAFullPageUsingTheGivenMetrics() throws {
        let apps = (1...5).map { installed("App \($0)", "com.example.\($0)") }
        let row = (1...5).map { "{\"bundleIdentifier\": \"com.example.\($0)\", \"name\": \"App \($0)\"}" }
            .joined(separator: ", ")
        let result = try restore(
            """
            {"format": "gridback-layout", "version": 1, "pages": [[\(row)]]}
            """,
            installed: apps,
            metrics: GridMetrics(columns: 2, rows: 1)
        )
        XCTAssertEqual(result.layout.metrics, GridMetrics(columns: 2, rows: 1))
        XCTAssertEqual(
            result.layout.pages,
            [
                [.app("com.example.1"), .app("com.example.2")],
                [.app("com.example.3"), .app("com.example.4")],
                [.app("com.example.5")]
            ]
        )
        XCTAssertEqual(result.detail, "5 apps restored.")
    }

    func testRestoreKeepsTheFirstCopyWhenAnAppIsRepeated() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[
                {"bundleIdentifier": "com.apple.Safari", "name": "Safari"},
                {"folder": "folder.work"}
              ]],
              "folders": [{
                "id": "folder.work",
                "name": "Work",
                "apps": [
                  {"bundleIdentifier": "com.apple.Safari", "name": "Safari"},
                  {"bundleIdentifier": "com.apple.Mail", "name": "Mail"}
                ]
              }]
            }
            """,
            installed: [installed("Safari", "com.apple.Safari"), installed("Mail", "com.apple.Mail")]
        )
        XCTAssertEqual(
            result.layout.pages,
            [[.app("com.apple.Safari"), .folder("folder.work")]]
        )
        XCTAssertEqual(result.layout.folders.first?.appIDs, ["com.apple.Mail"])
        XCTAssertEqual(result.restoredAppCount, 2)
        XCTAssertEqual(result.missingAppNames, [])
        XCTAssertEqual(result.detail, "2 apps restored.")
    }

    func testBlankFolderNameBecomesFolderAndLongNamesAreShortened() throws {
        let long = String(repeating: "a", count: 90)
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "pages": [[{"folder": "folder.blank"}, {"folder": "folder.long"}]],
              "folders": [
                {"id": "folder.blank", "name": "   ", "apps": [{"bundleIdentifier": "com.apple.Mail", "name": "Mail"}]},
                {"id": "folder.long", "name": "\(long)", "apps": [{"bundleIdentifier": "com.apple.Notes", "name": "Notes"}]}
              ]
            }
            """,
            installed: [installed("Mail", "com.apple.Mail"), installed("Notes", "com.apple.Notes")]
        )
        XCTAssertEqual(result.layout.folders.map(\.name), ["Folder", String(repeating: "a", count: 80)])
    }

    func testCaptureSkipsAFolderThatIsNotInTheLayout() throws {
        let layout = Layout(
            pages: [[.app("com.apple.Safari"), .folder("folder.missing")]],
            folders: [],
            metrics: .classic
        )
        let document = LayoutFile.capture(layout: layout, apps: [installed("Safari", "com.apple.Safari")])
        XCTAssertEqual(
            document.pages,
            [[.app(LayoutFileApp(bundleIdentifier: "com.apple.Safari", name: "Safari", path: nil))]]
        )
        let restored = try LayoutFile.restore(
            try LayoutFile.encode(document),
            installed: [installed("Safari", "com.apple.Safari")],
            metrics: .classic
        )
        XCTAssertEqual(restored.layout.pages, [[.app("com.apple.Safari")]])
    }

    func testUnknownKeysAreIgnored() throws {
        let result = try restore(
            """
            {
              "format": "gridback-layout",
              "version": 1,
              "note": "keep me",
              "pages": [[{"bundleIdentifier": "com.apple.Safari", "name": "Safari", "color": "blue"}]],
              "folders": []
            }
            """,
            installed: [installed("Safari", "com.apple.Safari")]
        )
        XCTAssertEqual(result.layout.orderedIDs, ["com.apple.Safari"])
        XCTAssertEqual(result.detail, "1 app restored.")
    }

    func testASavedStateFileIsNotALayout() {
        let state = """
        {"layout":{"metrics":{"columns":7,"rows":5},"pages":[["com.apple.Safari"]]},"shortcut":{"carbonModifiers":6144,"keyCode":5,"keyLabel":"G"},"version":2}
        """
        expect(.notALayout, json: state)
    }

    func testInvalidAndIncompatibleFiles() {
        expect(.unreadable, data: Data())
        expect(.unreadable, json: "not json")
        expect(.unreadable, json: "{")
        expect(.notALayout, json: "[]")
        expect(.notALayout, json: "{}")
        expect(.notALayout, json: "{\"format\": \"other\", \"version\": 1, \"pages\": []}")
        expect(.notALayout, json: "{\"version\": 1, \"pages\": []}")
        expect(.unsupportedVersion(2), json: "{\"format\": \"gridback-layout\", \"version\": 2, \"pages\": []}")
        expect(.unsupportedVersion(99), json: "{\"format\": \"gridback-layout\", \"version\": 99, \"pages\": []}")
        expect(.unsupportedVersion(0), json: "{\"format\": \"gridback-layout\", \"version\": 0, \"pages\": []}")
        expect(.unsupportedVersion(-1), json: "{\"format\": \"gridback-layout\", \"version\": -1, \"pages\": []}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1.5, \"pages\": []}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": true, \"pages\": []}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": \"1\", \"pages\": []}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1, \"pages\": \"nope\"}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1, \"pages\": [[\"Safari\"]]}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1, \"pages\": [[{\"bundleIdentifier\": 12, \"name\": \"Safari\"}]]}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1, \"pages\": [[{\"folder\": \"\"}]]}")
        expect(.unreadable, json: "{\"format\": \"gridback-layout\", \"version\": 1, \"pages\": [[{\"folder\": \"missing\"}]], \"folders\": []}")
        expect(
            .unreadable,
            json: """
            {"format":"gridback-layout","version":1,"pages":[],"folders":[{"id":"folder.a","name":"A","apps":[]},{"id":"folder.a","name":"B","apps":[]}]}
            """
        )
        expect(
            .unreadable,
            json: """
            {"format":"gridback-layout","version":1,"pages":[[{"folder":"folder.a"}]],"folders":[{"id":"folder.a","name":"A","apps":"Mail"}]}
            """
        )

        XCTAssertEqual(LayoutFileError.unreadable.title, "This layout file couldn't be read.")
        XCTAssertEqual(LayoutFileError.unreadable.detail, "Choose a file that GridBack exported.")
        XCTAssertEqual(LayoutFileError.notALayout.title, "This isn't a GridBack layout.")
        XCTAssertEqual(LayoutFileError.notALayout.detail, "Choose a file that GridBack exported.")
        XCTAssertEqual(LayoutFileError.unsupportedVersion(2).title, "This layout needs a newer GridBack.")
        XCTAssertEqual(LayoutFileError.unsupportedVersion(2).detail, "Update GridBack, then try again.")
        XCTAssertEqual(
            LayoutFileError.unsupportedVersion(0).title,
            "This layout file isn't one GridBack can use."
        )
        XCTAssertEqual(
            LayoutFileError.unsupportedVersion(0).detail,
            "Choose a file that GridBack exported."
        )
    }

    private func sampleLayout() -> Layout {
        Layout(
            pages: [
                [.app("com.apple.Safari"), .folder("folder.cafe"), .app("com.apple.Calendar")],
                [.app("com.apple.Music")]
            ],
            folders: [
                AppFolder(id: "folder.cafe", name: "Café", appIDs: ["com.apple.Mail", "com.apple.Notes"])
            ],
            metrics: .classic
        )
    }

    private func sampleApps() -> [AppRecord] {
        [
            installed("Safari", "com.apple.Safari"),
            installed("Mail", "com.apple.Mail"),
            installed("Notes", "com.apple.Notes"),
            installed("Calendar", "com.apple.Calendar"),
            installed("Music", "com.apple.Music")
        ]
    }

    private func installed(_ name: String, _ bundle: String) -> AppRecord {
        AppRecord(
            bundleIdentifier: bundle,
            bundlePath: "/Applications/\(name).app",
            displayName: name
        )
    }

    private func restore(
        _ json: String,
        installed: [AppRecord],
        metrics: GridMetrics = .classic
    ) throws -> LayoutRestoreResult {
        try LayoutFile.restore(Data(json.utf8), installed: installed, metrics: metrics)
    }

    private func expect(
        _ error: LayoutFileError,
        json: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        expect(error, data: Data(json.utf8), file: file, line: line)
    }

    private func expect(
        _ error: LayoutFileError,
        data: Data,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try LayoutFile.restore(data, installed: [], metrics: .classic),
            file: file,
            line: line
        ) { thrown in
            XCTAssertEqual(thrown as? LayoutFileError, error, file: file, line: line)
        }
    }
}
