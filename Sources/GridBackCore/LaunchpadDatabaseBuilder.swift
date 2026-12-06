import Foundation
import CLaunchpadSQL

/// Writes a Launchpad-shaped database for tests. The app does not call this.
struct LaunchpadDatabaseSeed {
    var info: [String: String] = [:]
    var items: [LaunchpadItem] = []
    var apps: [LaunchpadApp] = []
    var groups: [LaunchpadGroup] = []
    var downloading: [LaunchpadDownloading] = []
    var writeAheadLog: Bool = false

    init(
        info: [String: String] = [:],
        items: [LaunchpadItem] = [],
        apps: [LaunchpadApp] = [],
        groups: [LaunchpadGroup] = [],
        downloading: [LaunchpadDownloading] = [],
        writeAheadLog: Bool = false
    ) {
        self.info = info
        self.items = items
        self.apps = apps
        self.groups = groups
        self.downloading = downloading
        self.writeAheadLog = writeAheadLog
    }
}

struct LaunchpadDatabaseBuildError: Error, Equatable {
    var message: String
}

enum LaunchpadDatabaseBuilder {
    static func write(_ seed: LaunchpadDatabaseSeed, to databaseURL: URL) throws {
        let directory = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The last connection to a write-ahead database checkpoints and deletes the journal.
        // A journal that should survive is copied while that connection is still open.
        let workDirectory = directory.appendingPathComponent(".gridback-wal-\(UUID().uuidString)", isDirectory: true)
        let openURL = seed.writeAheadLog ? workDirectory.appendingPathComponent("db") : databaseURL
        if seed.writeAheadLog {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        } else if FileManager.default.fileExists(atPath: databaseURL.path) {
            try FileManager.default.removeItem(at: databaseURL)
        }
        defer {
            if seed.writeAheadLog {
                try? FileManager.default.removeItem(at: workDirectory)
            }
        }

        var db: OpaquePointer?
        let status = openURL.path.withCString { path in
            sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        }
        guard status == SQLITE_OK, let db else {
            if db != nil { sqlite3_close(db) }
            throw LaunchpadDatabaseBuildError(message: "open")
        }
        defer { sqlite3_close(db) }

        if seed.writeAheadLog {
            try execute(db, "PRAGMA journal_mode=WAL;")
            try execute(db, "PRAGMA wal_autocheckpoint=0;")
        }
        try execute(db, """
        CREATE TABLE dbinfo (key VARCHAR, value VARCHAR);
        CREATE TABLE items (rowid INTEGER PRIMARY KEY, uuid VARCHAR, flags INTEGER, type INTEGER, parent_id INTEGER, ordering INTEGER);
        CREATE TABLE apps (item_id INTEGER PRIMARY KEY, title VARCHAR, bundleid VARCHAR, storeid VARCHAR, category_id INTEGER, moddate REAL, bookmark BLOB);
        CREATE TABLE groups (item_id INTEGER PRIMARY KEY, category_id INTEGER, title VARCHAR);
        CREATE TABLE downloading_apps (item_id INTEGER PRIMARY KEY, title VARCHAR, bundleid VARCHAR, storeid VARCHAR, category_id INTEGER, install_progress REAL);
        """)
        for (key, value) in seed.info {
            try execute(db, "INSERT INTO dbinfo (key, value) VALUES (\(sql(key)), \(sql(value)));")
        }
        for item in seed.items {
            let parent = item.parentID.map(String.init) ?? "NULL"
            try execute(db, """
            INSERT INTO items (rowid, uuid, flags, type, parent_id, ordering)
            VALUES (\(item.rowid), \(sql(item.uuid)), \(item.flags), \(item.type), \(parent), \(item.ordering));
            """)
        }
        for app in seed.apps {
            try execute(db, """
            INSERT INTO apps (item_id, title, bundleid) VALUES (\(app.itemID), \(sql(app.title)), \(sql(app.bundleID)));
            """)
        }
        for group in seed.groups {
            try execute(db, "INSERT INTO groups (item_id, title) VALUES (\(group.itemID), \(sql(group.title)));")
        }
        for app in seed.downloading {
            try execute(db, """
            INSERT INTO downloading_apps (item_id, title, bundleid)
            VALUES (\(app.itemID), \(sql(app.title)), \(sql(app.bundleID)));
            """)
        }
        if seed.writeAheadLog {
            try preserveJournal(from: openURL, to: databaseURL)
        }
    }

    private static func preserveJournal(from openURL: URL, to databaseURL: URL) throws {
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: openURL.path + suffix)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let destination = URL(fileURLWithPath: databaseURL.path + suffix)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
        }
    }

    private static func execute(_ db: OpaquePointer, _ sqlText: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(db, sqlText, nil, nil, &error)
        guard status == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "sqlite"
            sqlite3_free(error)
            throw LaunchpadDatabaseBuildError(message: message)
        }
    }

    private static func sql(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
    }
}
