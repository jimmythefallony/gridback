import Foundation

/// One row from the Dock Launchpad `items` table.
public struct LaunchpadItem: Equatable, Sendable {
    public var rowid: Int64
    public var uuid: String
    public var flags: Int64
    public var type: Int64
    public var parentID: Int64?
    public var ordering: Int64

    public init(rowid: Int64, uuid: String, flags: Int64, type: Int64, parentID: Int64?, ordering: Int64) {
        self.rowid = rowid
        self.uuid = uuid
        self.flags = flags
        self.type = type
        self.parentID = parentID
        self.ordering = ordering
    }
}

/// One row from the Dock Launchpad `apps` table. The bookmark column is never read.
public struct LaunchpadApp: Equatable, Sendable {
    public var itemID: Int64
    public var title: String
    public var bundleID: String

    public init(itemID: Int64, title: String, bundleID: String) {
        self.itemID = itemID
        self.title = title
        self.bundleID = bundleID
    }
}

/// One row from the Dock Launchpad `groups` table. Pages have a blank title. Folders do not.
public struct LaunchpadGroup: Equatable, Sendable {
    public var itemID: Int64
    public var title: String

    public init(itemID: Int64, title: String) {
        self.itemID = itemID
        self.title = title
    }
}

/// One row from the Dock Launchpad `downloading_apps` table.
public struct LaunchpadDownloading: Equatable, Sendable {
    public var itemID: Int64
    public var title: String
    public var bundleID: String

    public init(itemID: Int64, title: String, bundleID: String) {
        self.itemID = itemID
        self.title = title
        self.bundleID = bundleID
    }
}

/// Rows copied out of a Launchpad database. Building this does not interpret the tree.
public struct LaunchpadSnapshot: Equatable, Sendable {
    public var info: [String: String]
    public var items: [LaunchpadItem]
    public var apps: [LaunchpadApp]
    public var groups: [LaunchpadGroup]
    public var downloading: [LaunchpadDownloading]

    public init(
        info: [String: String],
        items: [LaunchpadItem],
        apps: [LaunchpadApp],
        groups: [LaunchpadGroup],
        downloading: [LaunchpadDownloading]
    ) {
        self.info = info
        self.items = items
        self.apps = apps
        self.groups = groups
        self.downloading = downloading
    }
}
