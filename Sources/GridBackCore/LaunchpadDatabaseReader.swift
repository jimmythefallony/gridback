import Foundation
import CLaunchpadSQL

/// Copies a Launchpad database and reads the copy. The original file is never opened.
public enum LaunchpadDatabaseReader {
    /// Nil when the file is missing, unreadable, locked, or not a Launchpad database.
    public static func read(from databaseURL: URL) -> LaunchpadSnapshot? {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: databaseURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }

        let tempRoot = fileManager.temporaryDirectory
            .appendingPathComponent("gridback-launchpad-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        defer { try? fileManager.removeItem(at: tempRoot) }

        let copyURL = tempRoot.appendingPathComponent("db")
        do {
            try copyBytes(from: databaseURL, to: copyURL)
            try copySidecarIfPresent(databaseURL, suffix: "-wal", beside: copyURL)
            try copySidecarIfPresent(databaseURL, suffix: "-shm", beside: copyURL)
        } catch {
            return nil
        }
        return readCopy(at: copyURL)
    }

    /// Byte copy. A symbolic link is read, and the bytes are written only inside the private directory.
    private static func copyBytes(from source: URL, to destination: URL) throws {
        let data = try Data(contentsOf: source)
        try data.write(to: destination, options: [.atomic])
    }

    private static func copySidecarIfPresent(_ databaseURL: URL, suffix: String, beside copyURL: URL) throws {
        let source = URL(fileURLWithPath: databaseURL.path + suffix)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return
        }
        try copyBytes(from: source, to: URL(fileURLWithPath: copyURL.path + suffix))
    }

    /// The copy is opened read-only. If that cannot read a write-ahead journal, the copy
    /// alone is opened so the journal can be applied. The original path is not opened.
    private static func readCopy(at copyURL: URL) -> LaunchpadSnapshot? {
        if let db = openDatabase(path: copyURL.path, readOnly: true) {
            if let snapshot = decode(db) {
                sqlite3_close(db)
                return snapshot
            }
            sqlite3_close(db)
        }
        let sharedMemory = URL(fileURLWithPath: copyURL.path + "-shm")
        try? FileManager.default.removeItem(at: sharedMemory)
        guard let db = openDatabase(path: copyURL.path, readOnly: false) else { return nil }
        defer { sqlite3_close(db) }
        return decode(db)
    }

    private static func openDatabase(path: String, readOnly: Bool) -> OpaquePointer? {
        var db: OpaquePointer?
        let flags: Int32 = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        let status = path.withCString { sqlite3_open_v2($0, &db, flags, nil) }
        guard status == SQLITE_OK, let db else {
            if db != nil { sqlite3_close(db) }
            return nil
        }
        sqlite3_busy_timeout(db, 0)
        return db
    }

    private static func decode(_ db: OpaquePointer) -> LaunchpadSnapshot? {
        var info: [String: String] = [:]
        var items: [LaunchpadItem] = []
        var apps: [LaunchpadApp] = []
        var groups: [LaunchpadGroup] = []
        var downloading: [LaunchpadDownloading] = []

        guard query(db, "SELECT key, value FROM dbinfo", { row in
            let key = row.text(0).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, info[key] == nil else { return }
            info[key] = row.text(1).trimmingCharacters(in: .whitespacesAndNewlines)
        }) else { return nil }

        guard query(db, "SELECT rowid, uuid, flags, type, parent_id, ordering FROM items", { row in
            items.append(LaunchpadItem(
                rowid: row.int(0),
                uuid: row.text(1),
                flags: row.int(2),
                type: row.int(3),
                parentID: row.intOrNil(4),
                ordering: row.int(5)
            ))
        }) else { return nil }

        guard query(db, "SELECT item_id, title, bundleid FROM apps", { row in
            apps.append(LaunchpadApp(itemID: row.int(0), title: row.text(1), bundleID: row.text(2)))
        }) else { return nil }

        guard query(db, "SELECT item_id, title FROM groups", { row in
            groups.append(LaunchpadGroup(itemID: row.int(0), title: row.text(1)))
        }) else { return nil }

        guard query(db, "SELECT item_id, title, bundleid FROM downloading_apps", { row in
            downloading.append(LaunchpadDownloading(itemID: row.int(0), title: row.text(1), bundleID: row.text(2)))
        }) else { return nil }

        return LaunchpadSnapshot(info: info, items: items, apps: apps, groups: groups, downloading: downloading)
    }

    private static func query(_ db: OpaquePointer, _ sql: String, _ body: (LaunchpadSQLRow) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            return false
        }
        defer { sqlite3_finalize(statement) }
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_ROW {
                body(LaunchpadSQLRow(statement: statement))
            } else if step == SQLITE_DONE {
                return true
            } else {
                return false
            }
        }
    }
}

private struct LaunchpadSQLRow {
    var statement: OpaquePointer

    func int(_ index: Int32) -> Int64 {
        sqlite3_column_int64(statement, index)
    }

    func intOrNil(_ index: Int32) -> Int64? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        return sqlite3_column_int64(statement, index)
    }

    func text(_ index: Int32) -> String {
        guard let raw = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: raw)
    }
}
