import XCTest
@testable import GridBackCore

final class LaunchpadImportTests: XCTestCase {
    func testPagesFoldersHoldingWidgetsDuplicatesAndTypeCodes() throws {
        let hidden = "com.example.hidden"
        let first = "com.example.first"
        let later = "com.example.later"
        let mail = "com.example.mail"
        let notes = "com.example.notes"
        let calendar = "com.example.calendar"
        let music = "com.example.music"
        let fetching = "com.example.fetching"
        let otherRootApp = "com.example.version"
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1", "version_root": "100"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(100, "VERSION-ROOT", 1, nil, 0),
                    item(101, "VERSION-PAGE", 3, 100, 0),
                    item(102, "VERSION-APP", 4, 101, 0),
                    item(2, "HOLDINGPAGE", 3, 1, 0),
                    item(5, "HELD-APP", 4, 2, 0),
                    item(3, "PAGE-B", 3, 1, 2),
                    item(4, "PAGE-A", 3, 1, 1),
                    item(20, "LATER", 4, 4, 1),
                    item(21, "FIRST", 4, 4, 0),
                    item(22, "WORK", 2, 4, 2),
                    item(23, "WORK-PAGE", 3, 22, 0),
                    item(24, "MAIL", 4, 23, 0),
                    item(25, "NOTES", 4, 23, 1),
                    item(26, "WIDGET-1", 6, 4, 3),
                    item(27, "CALENDAR", 4, 4, 4),
                    item(30, "MUSIC", 4, 3, 0),
                    item(31, "FETCHING", 5, 3, 1),
                    item(32, "FIRST-AGAIN", 4, 3, 2)
                ],
                apps: [
                    appRow(102, "Version", otherRootApp),
                    appRow(5, "Hidden", hidden),
                    appRow(20, "Later", later),
                    appRow(21, "First", first),
                    appRow(24, "Mail", mail),
                    appRow(25, "Notes", notes),
                    appRow(27, "Calendar", calendar),
                    appRow(30, "Music", music),
                    appRow(32, "First again", first)
                ],
                groups: [
                    group(1, ""),
                    group(2, ""),
                    group(3, ""),
                    group(4, ""),
                    group(22, "Work"),
                    group(23, "")
                ],
                downloading: [LaunchpadDownloading(itemID: 31, title: "Fetching", bundleID: fetching)]
            ),
            installed: [hidden, first, later, mail, notes, calendar, music, fetching, otherRootApp].map {
                installed($0, $0)
            }
        )

        XCTAssertEqual(
            tiles(plan.layout),
            [
                [first, later, "Work:\(mail)+\(notes)", calendar],
                [music]
            ]
        )
        XCTAssertEqual(plan.pages, 2)
        XCTAssertEqual(plan.folders, 1)
        XCTAssertEqual(plan.appsImported, 6)
        XCTAssertEqual(plan.skipped, 3)
        XCTAssertFalse(plan.layout.orderedIDs.contains(hidden))
        XCTAssertFalse(plan.layout.orderedIDs.contains(otherRootApp))
        XCTAssertEqual(plan.layout.folders.map(\.name), ["Work"])
        XCTAssertEqual(plan.typeCodes.roleForType[1], .root)
        XCTAssertEqual(plan.typeCodes.roleForType[2], .folder)
        XCTAssertEqual(plan.typeCodes.roleForType[3], .page)
        XCTAssertEqual(plan.typeCodes.roleForType[4], .app)
        XCTAssertEqual(plan.typeCodes.roleForType[5], .downloading)
        XCTAssertEqual(plan.typeCodes.roleForType[6], .widget)
        XCTAssertTrue(plan.typeCodes.mixed.isEmpty)
        XCTAssertEqual(plan.typeCodes.extraRoots, 1)
    }

    func testNameMatchBlankNamesAndAmbiguousNames() throws {
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(10, "CAL", 4, 2, 0),
                    item(11, "MAIL", 4, 2, 1),
                    item(12, "HELP", 4, 2, 2),
                    item(13, "NOTES", 4, 2, 3),
                    item(14, "BLANK-BUNDLE", 4, 2, 4),
                    item(15, "TWIN-1", 4, 2, 5),
                    item(16, "TWIN-2", 4, 2, 6),
                    item(17, "LOWER", 4, 2, 7),
                    item(18, "FOLDER", 2, 2, 8),
                    item(19, "FOLDER-PAGE", 3, 18, 0),
                    item(20, "ONE", 4, 19, 0),
                    item(21, "TWO", 4, 19, 1)
                ],
                apps: [
                    appRow(10, "Calendar", "com.old.calendar"),
                    appRow(11, "Mail", "com.apple.Mail"),
                    appRow(12, "Helper", "com.missing.helper"),
                    appRow(13, "Notes", "com.missing.notes"),
                    appRow(14, "Calendar", ""),
                    appRow(15, "Twin", "com.twin.1"),
                    appRow(16, "Twin", "com.twin.2"),
                    appRow(17, "mail", "com.missing.mail"),
                    appRow(20, "One", "com.example.one"),
                    appRow(21, "Two", "com.example.two")
                ],
                groups: [group(18, "   "), group(19, "")]
            ),
            installed: [
                installed("Calendar", "com.new.calendar"),
                installed("Mail", "com.apple.Mail"),
                installed("Helper", "com.helper.a"),
                installed("Helper", "com.helper.b"),
                installed("Notes", "com.only.notes"),
                installed("Twin", "com.twin.installed"),
                installed("One", "com.example.one"),
                installed("Two", "com.example.two")
            ]
        )

        XCTAssertEqual(
            tiles(plan.layout),
            [["com.new.calendar", "com.apple.Mail", "com.only.notes", "Folder:com.example.one+com.example.two"]]
        )
        XCTAssertEqual(plan.appsImported, 5)
        XCTAssertEqual(plan.skipped, 5)
        XCTAssertEqual(plan.folders, 1)
    }

    func testNestedFoldersFlattenInOrderAndAShellOfOneAppOpens() throws {
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(10, "A", 4, 2, 0),
                    item(11, "OUTER", 2, 2, 1),
                    item(12, "OUTER-PAGE", 3, 11, 0),
                    item(13, "B", 4, 12, 0),
                    item(14, "INNER", 2, 12, 1),
                    item(15, "INNER-PAGE", 3, 14, 0),
                    item(16, "C", 4, 15, 0),
                    item(17, "D", 4, 15, 1),
                    item(18, "E", 4, 12, 2),
                    item(19, "F", 4, 2, 2),
                    item(20, "SHELL", 2, 2, 3),
                    item(21, "SHELL-PAGE", 3, 20, 0),
                    item(22, "GEM-FOLDER", 2, 21, 0),
                    item(23, "GEM-PAGE", 3, 22, 0),
                    item(24, "GEM", 4, 23, 0)
                ],
                apps: [
                    appRow(10, "A", "com.example.a"),
                    appRow(13, "B", "com.example.b"),
                    appRow(16, "C", "com.example.c"),
                    appRow(17, "D", "com.example.d"),
                    appRow(18, "E", "com.example.e"),
                    appRow(19, "F", "com.example.f"),
                    appRow(24, "Gem", "com.example.gem")
                ],
                groups: [
                    group(11, "Outer"),
                    group(14, "Inner"),
                    group(20, "Shell"),
                    group(22, "GemFolder")
                ]
            ),
            installed: ["a", "b", "c", "d", "e", "f", "gem"].map { installed($0, "com.example.\($0)") }
        )

        XCTAssertEqual(
            tiles(plan.layout),
            [[
                "com.example.a",
                "Outer:com.example.b+com.example.c+com.example.d+com.example.e",
                "com.example.f",
                "com.example.gem"
            ]]
        )
        XCTAssertEqual(plan.folders, 1)
        XCTAssertEqual(plan.layout.folders.map(\.name), ["Outer"])
        XCTAssertEqual(plan.appsImported, 7)
        XCTAssertEqual(plan.skipped, 0)
    }

    func testOverCapacityPageSpillsAndKeepsAFolderTogether() throws {
        let metrics = GridMetrics(columns: 2, rows: 2)
        let spilled = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [item(1, "ROOT", 1, nil, 0), item(2, "PAGE", 3, 1, 1)]
                    + (0..<6).map { item(Int64(10 + $0), "APP-\($0)", 4, 2, Int64($0)) },
                apps: (0..<6).map { appRow(Int64(10 + $0), "App \($0)", "com.example.\($0)") }
            ),
            installed: (0..<6).map { installed("App \($0)", "com.example.\($0)") },
            metrics: metrics
        )
        XCTAssertEqual(
            tiles(spilled.layout),
            [
                ["com.example.0", "com.example.1", "com.example.2", "com.example.3"],
                ["com.example.4", "com.example.5"]
            ]
        )
        XCTAssertEqual(spilled.pages, 2)

        let withFolder = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(10, "A", 4, 2, 0),
                    item(11, "B", 4, 2, 1),
                    item(12, "C", 4, 2, 2),
                    item(13, "FOLDER", 2, 2, 3),
                    item(14, "FOLDER-PAGE", 3, 13, 0),
                    item(15, "D", 4, 14, 0),
                    item(16, "E", 4, 14, 1),
                    item(17, "F", 4, 2, 4)
                ],
                apps: [
                    appRow(10, "A", "com.example.a"),
                    appRow(11, "B", "com.example.b"),
                    appRow(12, "C", "com.example.c"),
                    appRow(15, "D", "com.example.d"),
                    appRow(16, "E", "com.example.e"),
                    appRow(17, "F", "com.example.f")
                ],
                groups: [group(13, "Pair")]
            ),
            installed: ["a", "b", "c", "d", "e", "f"].map { installed($0, "com.example.\($0)") },
            metrics: metrics
        )
        XCTAssertEqual(
            tiles(withFolder.layout),
            [
                ["com.example.a", "com.example.b", "com.example.c", "Pair:com.example.d+com.example.e"],
                ["com.example.f"]
            ]
        )
    }

    func testEmptyFolderIsDroppedAndAOneAppFolderBecomesAnApp() throws {
        let kept = "com.example.kept"
        let solo = "com.example.solo"
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(10, "EMPTY", 2, 2, 0),
                    item(11, "EMPTY-PAGE", 3, 10, 0),
                    item(12, "GONE", 4, 11, 0),
                    item(13, "SOLO", 2, 2, 1),
                    item(14, "SOLO-PAGE", 3, 13, 0),
                    item(15, "SOLO-APP", 4, 14, 0),
                    item(16, "PAIR", 2, 2, 2),
                    item(17, "PAIR-PAGE", 3, 16, 0),
                    item(18, "GONE-2", 4, 17, 0),
                    item(19, "KEPT", 4, 17, 1)
                ],
                apps: [
                    appRow(12, "Gone", "com.example.gone"),
                    appRow(15, "Solo", solo),
                    appRow(18, "Gone", "com.example.gone2"),
                    appRow(19, "Kept", kept)
                ],
                groups: [group(10, "Empty"), group(13, "Solo"), group(16, "Pair")]
            ),
            installed: [installed("Solo", solo), installed("Kept", kept)]
        )

        XCTAssertEqual(tiles(plan.layout), [[solo, kept]])
        XCTAssertEqual(plan.folders, 0)
        XCTAssertEqual(plan.appsImported, 2)
        XCTAssertEqual(plan.skipped, 2)
    }

    func testScrambledTypeNumbersStillFollowTheTree() throws {
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "8"],
                items: [
                    item(8, "ROOT-UUID", 9, nil, 0),
                    item(9, "PAGE", 9, 8, 1),
                    item(10, "APP", 9, 9, 0)
                ],
                apps: [appRow(10, "Safari", "com.example.safari")],
                groups: [group(8, ""), group(9, "")]
            ),
            installed: [installed("Safari", "com.example.safari")]
        )
        XCTAssertEqual(tiles(plan.layout), [["com.example.safari"]])
        XCTAssertEqual(plan.appsImported, 1)
        XCTAssertNil(plan.typeCodes.roleForType[4])
        XCTAssertEqual(plan.typeCodes.mixed[9]?.count, 3)
    }

    func testRootMayBeNamedByUuid() throws {
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "ROOT-UUID"],
                items: [
                    item(4, "ROOT-UUID", 1, nil, 0),
                    item(5, "PAGE", 3, 4, 1),
                    item(6, "APP", 4, 5, 0)
                ],
                apps: [appRow(6, "Maps", "com.example.maps")]
            ),
            installed: [installed("Maps", "com.example.maps")]
        )
        XCTAssertEqual(plan.layout.orderedIDs, ["com.example.maps"])
    }

    func testInstalledAppsMissingFromTheOldLayoutAreAppended() throws {
        let plan = try convert(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(3, "APP", 4, 2, 0)
                ],
                apps: [appRow(3, "Safari", "com.example.safari")]
            ),
            installed: [installed("Safari", "com.example.safari")]
        )
        let merged = LayoutEditor.merge(
            existing: plan.layout,
            discovered: [
                installed("Safari", "com.example.safari"),
                installed("Zebra", "com.example.zebra"),
                installed("Alpha", "com.example.alpha")
            ]
        )
        XCTAssertEqual(merged.orderedIDs, ["com.example.safari", "com.example.alpha", "com.example.zebra"])
    }

    func testMissingAndDamagedFilesLeaveTheOriginalUnchanged() throws {
        let directory = try makeDirectory()
        let missing = directory.appendingPathComponent("missing")
        XCTAssertNil(LaunchpadDatabaseReader.read(from: missing))

        let folder = directory.appendingPathComponent("not-a-file", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertNil(LaunchpadDatabaseReader.read(from: folder))

        let damaged = directory.appendingPathComponent("damaged")
        let bytes = Data("this is not a sqlite database".utf8)
        try bytes.write(to: damaged)
        let before = checksum(bytes)
        let modified = try modificationDate(damaged)
        XCTAssertNil(LaunchpadDatabaseReader.read(from: damaged))
        let after = try Data(contentsOf: damaged)
        XCTAssertEqual(after, bytes)
        XCTAssertEqual(checksum(after), before)
        XCTAssertEqual(try modificationDate(damaged), modified)

        let emptyPlan = LaunchpadLayoutConverter.convert(
            snapshot: LaunchpadSnapshot(info: [:], items: [], apps: [], groups: [], downloading: []),
            installed: [installed("Safari", "com.example.safari")],
            metrics: .classic
        )
        XCTAssertEqual(emptyPlan.appsImported, 0)
        XCTAssertEqual(emptyPlan.pages, 0)
        XCTAssertTrue(emptyPlan.layout.pages.isEmpty)
    }

    func testReadingDoesNotChangeTheOriginalDatabase() throws {
        let directory = try makeDirectory()
        let database = directory.appendingPathComponent("db")
        try LaunchpadDatabaseBuilder.write(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(3, "APP", 4, 2, 0)
                ],
                apps: [appRow(3, "Safari", "com.example.safari")],
                writeAheadLog: true
            ),
            to: database
        )
        let before = try fileBytes(directory)
        let dates = try modificationDates(directory)
        let checksums = before.mapValues(checksum)
        let plan = try XCTUnwrap(LaunchpadImport.plan(
            at: database,
            installed: [installed("Safari", "com.example.safari")],
            metrics: .classic
        ))
        XCTAssertEqual(plan.layout.orderedIDs, ["com.example.safari"])
        XCTAssertEqual(try fileBytes(directory), before)
        XCTAssertEqual(try modificationDates(directory), dates)
        for (name, hash) in checksums {
            XCTAssertEqual(checksum(try XCTUnwrap(before[name])), hash)
        }
        XCTAssertNotNil(before["db-wal"])
    }

    func testFirstRunPromptIsNeverOfferedWhenStateFileExists() throws {
        let directory = try makeDirectory()
        let store = PersistenceStore(directoryURL: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.stateURL.path))
        XCTAssertTrue(LaunchpadImportPrompt.shouldOffer(
            stateFileExists: FileManager.default.fileExists(atPath: store.stateURL.path),
            appsImported: 4
        ))
        XCTAssertFalse(LaunchpadImportPrompt.shouldOffer(stateFileExists: false, appsImported: 0))

        let older = """
        {"layout":{"folders":[],"metrics":{"columns":7,"rows":5},"pages":[["com.example.safari"]]},"shortcut":{"carbonModifiers":6144,"keyCode":5,"keyLabel":"G"},"version":2}
        """
        try Data(older.utf8).write(to: store.stateURL)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertFalse(loaded.launchpadImportAsked)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.stateURL.path))
        XCTAssertFalse(LaunchpadImportPrompt.shouldOffer(
            stateFileExists: FileManager.default.fileExists(atPath: store.stateURL.path),
            appsImported: 4
        ))
        XCTAssertFalse(LaunchpadImportPrompt.shouldOffer(stateFileExists: true, appsImported: 99))

        var answered = loaded
        answered.launchpadImportAsked = true
        try store.save(answered)
        let saved = try XCTUnwrap(store.load())
        XCTAssertTrue(saved.launchpadImportAsked)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.stateURL)) as? [String: Any])
        XCTAssertEqual(json[PersistedState.launchpadImportAskedKey] as? Bool, true)
        XCTAssertFalse(LaunchpadImportPrompt.shouldOffer(stateFileExists: true, appsImported: 4))
        XCTAssertEqual(LaunchpadImportPrompt.firstRunTitle, "GridBack found your old Launchpad layout")
        XCTAssertEqual(
            LaunchpadImportPrompt.firstRunDetail(pages: 1, folders: 1, apps: 1),
            "1 page, 1 folder, 1 app still installed. Bring it into GridBack?"
        )
        XCTAssertEqual(
            LaunchpadImportPrompt.firstRunDetail(pages: 2, folders: 1, apps: 5),
            "2 pages, 1 folder, 5 apps still installed. Bring it into GridBack?"
        )
        XCTAssertEqual(LaunchpadImportPrompt.settingsTitle, "GridBack will replace your current layout")
        XCTAssertEqual(
            LaunchpadImportPrompt.settingsDetail(pages: 2, folders: 1, apps: 5),
            "2 pages, 1 folder, 5 apps still installed. A backup of the current layout is saved first."
        )
    }

    func testAModalAlertRequiresTheCarbonHotkeyToBeRegisteredAgain() {
        XCTAssertEqual(ModalAlertHotkey.registration(afterModalAlert: false), .keep)
        XCTAssertEqual(ModalAlertHotkey.registration(afterModalAlert: true), .reregister)
    }

    func testBackupCopiesStateBesideTheOriginal() throws {
        let directory = try makeDirectory()
        let store = PersistenceStore(directoryURL: directory)
        let state = PersistedState(
            layout: Layout(pages: [["com.example.safari"]], metrics: .classic),
            shortcut: .default
        )
        try store.save(state)
        let original = try Data(contentsOf: store.stateURL)
        let backup = try XCTUnwrap(store.backupStateFile(now: Date(timeIntervalSince1970: 1_700_000_000)))
        XCTAssertEqual(backup.lastPathComponent, "state.json.before-launchpad-import-1700000000")
        XCTAssertEqual(try Data(contentsOf: backup), original)
        XCTAssertEqual(try Data(contentsOf: store.stateURL), original)
        XCTAssertEqual(try store.load(), state.repaired())
    }

    func testAvailabilityReasons() throws {
        let metrics = GridMetrics.classic
        XCTAssertEqual(
            LaunchpadImport.availability(at: nil, installed: [], metrics: metrics),
            .blocked(.noDatabase)
        )
        XCTAssertEqual(
            LaunchpadImportBlock.noDatabase.reason,
            "No old Launchpad layout was found on this Mac."
        )
        XCTAssertEqual(
            LaunchpadImportBlock.nothingInstalled.reason,
            "None of the apps in that layout are still installed."
        )

        let directory = try makeDirectory()
        let database = directory.appendingPathComponent("db")
        try LaunchpadDatabaseBuilder.write(
            LaunchpadDatabaseSeed(
                info: ["launchpad_root": "1"],
                items: [
                    item(1, "ROOT", 1, nil, 0),
                    item(2, "PAGE", 3, 1, 1),
                    item(3, "APP", 4, 2, 0)
                ],
                apps: [appRow(3, "Gone", "com.example.gone")]
            ),
            to: database
        )
        XCTAssertEqual(
            LaunchpadImport.availability(at: database, installed: [], metrics: metrics),
            .blocked(.nothingInstalled)
        )
        XCTAssertEqual(
            LaunchpadImport.availability(
                at: database,
                installed: [installed("Gone", "com.example.gone")],
                metrics: metrics
            ),
            .ready
        )
        XCTAssertNil(LaunchpadImportAvailability.ready.reason)
    }

    func testUserDirectoryIsResolvedWithoutAShell() {
        #if canImport(Darwin)
        let url = LaunchpadDatabaseLocation.defaultDatabaseURL()
        XCTAssertTrue(url?.path.hasSuffix("com.apple.dock.launchpad/db/db") == true)
        #else
        XCTAssertNil(LaunchpadDatabaseLocation.defaultDatabaseURL())
        #endif
    }

    private func convert(
        _ seed: LaunchpadDatabaseSeed,
        installed apps: [AppRecord],
        metrics: GridMetrics = .classic
    ) throws -> LaunchpadImportPlan {
        let directory = try makeDirectory()
        let database = directory.appendingPathComponent("db")
        try LaunchpadDatabaseBuilder.write(seed, to: database)
        let snapshot = try XCTUnwrap(LaunchpadDatabaseReader.read(from: database))
        return LaunchpadLayoutConverter.convert(snapshot: snapshot, installed: apps, metrics: metrics)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gridback-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func item(_ rowid: Int64, _ uuid: String, _ type: Int64, _ parent: Int64?, _ ordering: Int64) -> LaunchpadItem {
        LaunchpadItem(rowid: rowid, uuid: uuid, flags: 0, type: type, parentID: parent, ordering: ordering)
    }

    private func appRow(_ item: Int64, _ title: String, _ bundle: String) -> LaunchpadApp {
        LaunchpadApp(itemID: item, title: title, bundleID: bundle)
    }

    private func group(_ item: Int64, _ title: String) -> LaunchpadGroup {
        LaunchpadGroup(itemID: item, title: title)
    }

    private func installed(_ name: String, _ bundle: String) -> AppRecord {
        AppRecord(bundleIdentifier: bundle, bundlePath: "/Applications/\(bundle).app", displayName: name)
    }

    private func tiles(_ layout: Layout) -> [[String]] {
        layout.pages.map { page in
            page.map { item in
                switch item {
                case .app(let id):
                    return id
                case .folder(let id):
                    let folder = layout.folder(id)
                    return "\(folder?.name ?? ""):\(folder?.appIDs.joined(separator: "+") ?? "")"
                }
            }
        }
    }

    private func checksum(_ data: Data) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    private func fileBytes(_ directory: URL) throws -> [String: Data] {
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
        var files: [String: Data] = [:]
        for url in urls {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey])
            if values.isDirectory == true { continue }
            files[url.lastPathComponent] = try Data(contentsOf: url)
        }
        return files
    }

    private func modificationDates(_ directory: URL) throws -> [String: Date] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]
        )
        var dates: [String: Date] = [:]
        for url in urls {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            if values.isDirectory == true { continue }
            dates[url.lastPathComponent] = values.contentModificationDate
        }
        return dates
    }

    private func modificationDate(_ url: URL) throws -> Date? {
        try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
