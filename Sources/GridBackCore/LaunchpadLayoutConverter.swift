import Foundation

/// What an item is, decided from the tree rather than from the type column.
public enum LaunchpadStructuralRole: String, Equatable, Hashable, Sendable, CaseIterable {
    case root
    case folder
    case page
    case app
    case downloading
    case widget
}

/// How the stored type numbers line up with the tree under `launchpad_root`.
public struct LaunchpadTypeCodes: Equatable, Sendable {
    /// A type number that had one role inside the Launchpad tree.
    public var roleForType: [Int: LaunchpadStructuralRole]
    /// A type number that showed up as more than one role.
    public var mixed: [Int: [LaunchpadStructuralRole]]
    /// Items with the root's type number that are not under `launchpad_root`.
    public var extraRoots: Int

    public static let none = LaunchpadTypeCodes(roleForType: [:], mixed: [:], extraRoots: 0)

    public init(roleForType: [Int: LaunchpadStructuralRole], mixed: [Int: [LaunchpadStructuralRole]], extraRoots: Int) {
        self.roleForType = roleForType
        self.mixed = mixed
        self.extraRoots = extraRoots
    }
}

/// A Launchpad tree turned into GridBack pages. Apps that are installed now but missing
/// from this layout are appended later by `LayoutEditor.merge`.
public struct LaunchpadImportPlan: Equatable, Sendable {
    public var layout: Layout
    public var pages: Int
    public var folders: Int
    public var appsImported: Int
    public var skipped: Int
    public var typeCodes: LaunchpadTypeCodes

    public init(
        layout: Layout,
        pages: Int,
        folders: Int,
        appsImported: Int,
        skipped: Int,
        typeCodes: LaunchpadTypeCodes
    ) {
        self.layout = layout
        self.pages = pages
        self.folders = folders
        self.appsImported = appsImported
        self.skipped = skipped
        self.typeCodes = typeCodes
    }
}

/// Pure mapping from Launchpad rows to a GridBack layout.
///
/// The root is the item named by `dbinfo.launchpad_root` (a row id, or a uuid when the
/// value is not a row id). Its children are pages. A page child listed in `apps` is an app.
/// A page child that itself has children is a folder, and that folder's children are pages.
/// A nested folder is flattened in order. A leaf that is not an app is a widget.
/// `downloading_apps` is skipped. Pages whose uuid starts with HOLDINGPAGE are skipped.
/// The type column is reported and is not used to place an icon.
public enum LaunchpadLayoutConverter {
    public static func convert(
        snapshot: LaunchpadSnapshot,
        installed: [AppRecord],
        metrics: GridMetrics
    ) -> LaunchpadImportPlan {
        let metrics = metrics.clamped
        let tree = LaunchpadTree(snapshot: snapshot)
        guard let root = tree.root else {
            return LaunchpadImportPlan(
                layout: Layout(pages: [], folders: [], metrics: metrics),
                pages: 0,
                folders: 0,
                appsImported: 0,
                skipped: 0,
                typeCodes: .none
            )
        }

        var rawPages: [[LaunchpadTile]] = []
        for child in root.children where child.role == .page {
            let tiles = pageTiles(child)
            if !tiles.isEmpty {
                rawPages.append(tiles)
            }
        }

        let titleCounts = launchpadTitleCounts(in: rawPages, apps: tree.apps)
        let installedByBundle = bundleIndex(installed)
        let installedByName = nameIndex(installed)
        let installedNameCounts = nameCounts(installed)
        var seen = Set<String>()
        var skipped = 0
        var pages: [[GridItem]] = []
        var folders: [AppFolder] = []

        func resolve(_ node: LaunchpadNode) -> String? {
            guard let app = tree.apps[node.item.rowid] else {
                skipped += 1
                return nil
            }
            let bundle = trimmed(app.bundleID)
            guard !bundle.isEmpty else {
                skipped += 1
                return nil
            }
            let title = trimmed(app.title)
            let id: String
            if let match = installedByBundle[bundle] {
                id = match.id
            } else if !title.isEmpty,
                      titleCounts[title] == 1,
                      installedNameCounts[title] == 1,
                      let match = installedByName[title] {
                id = match.id
            } else {
                skipped += 1
                return nil
            }
            guard seen.insert(id).inserted else {
                skipped += 1
                return nil
            }
            return id
        }

        for rawPage in rawPages {
            var page: [GridItem] = []
            for tile in rawPage {
                switch tile {
                case .skip:
                    skipped += 1
                case .app(let node):
                    if let id = resolve(node) {
                        page.append(.app(id))
                    }
                case .folder(let node, let contents):
                    var ids: [String] = []
                    for content in contents {
                        switch content {
                        case .skip:
                            skipped += 1
                        case .app(let nested):
                            if let id = resolve(nested) {
                                ids.append(id)
                            }
                        case .folder:
                            break
                        }
                    }
                    guard !ids.isEmpty else { continue }
                    let folder = AppFolder(id: folderID(node), name: folderName(node, groups: tree.groups), appIDs: ids)
                    folders.append(folder)
                    page.append(.folder(folder.id))
                }
            }
            if !page.isEmpty {
                pages.append(page)
            }
        }

        var layout = Layout(pages: pages, folders: folders, metrics: metrics)
        layout = dissolveSingleAppFolders(layout)
        layout = LayoutEditor.repair(layout)
        return LaunchpadImportPlan(
            layout: layout,
            pages: layout.pages.count,
            folders: layout.folders.count,
            appsImported: layout.orderedIDs.count,
            skipped: skipped,
            typeCodes: tree.typeCodes
        )
    }
}

private enum LaunchpadTile {
    case skip
    case app(LaunchpadNode)
    case folder(LaunchpadNode, [LaunchpadTile])
}

private struct LaunchpadNode {
    var item: LaunchpadItem
    var role: LaunchpadStructuralRole
    var children: [LaunchpadNode]
}

private struct LaunchpadTree {
    var root: LaunchpadNode?
    var apps: [Int64: LaunchpadApp]
    var groups: [Int64: LaunchpadGroup]
    var typeCodes: LaunchpadTypeCodes

    init(snapshot: LaunchpadSnapshot) {
        apps = Dictionary(snapshot.apps.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        groups = Dictionary(snapshot.groups.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        let downloading = Dictionary(snapshot.downloading.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        let children = Self.children(of: snapshot.items)
        guard let rootItem = Self.rootItem(in: snapshot) else {
            root = nil
            typeCodes = .none
            return
        }
        var visiting = Set<Int64>()
        let built = Self.makeNode(
            item: rootItem,
            role: .root,
            children: children,
            apps: apps,
            downloading: downloading,
            visiting: &visiting
        )
        root = built
        typeCodes = Self.typeCodes(root: built, items: snapshot.items)
    }

    private static func rootItem(in snapshot: LaunchpadSnapshot) -> LaunchpadItem? {
        guard let raw = snapshot.info["launchpad_root"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        if let rowid = Int64(raw), let item = snapshot.items.first(where: { $0.rowid == rowid }) {
            return item
        }
        return snapshot.items.first(where: { $0.uuid == raw })
    }

    private static func children(of items: [LaunchpadItem]) -> [Int64: [LaunchpadItem]] {
        var map: [Int64: [LaunchpadItem]] = [:]
        for item in items {
            guard let parent = item.parentID else { continue }
            map[parent, default: []].append(item)
        }
        for key in map.keys {
            map[key]?.sort { lhs, rhs in
                if lhs.ordering != rhs.ordering { return lhs.ordering < rhs.ordering }
                return lhs.rowid < rhs.rowid
            }
        }
        return map
    }

    private static func makeNode(
        item: LaunchpadItem,
        role: LaunchpadStructuralRole,
        children: [Int64: [LaunchpadItem]],
        apps: [Int64: LaunchpadApp],
        downloading: [Int64: LaunchpadDownloading],
        visiting: inout Set<Int64>
    ) -> LaunchpadNode {
        guard visiting.insert(item.rowid).inserted else {
            return LaunchpadNode(item: item, role: role, children: [])
        }
        defer { visiting.remove(item.rowid) }
        let kids: [LaunchpadItem]
        switch role {
        case .app, .downloading, .widget:
            kids = []
        case .root, .page, .folder:
            kids = children[item.rowid] ?? []
        }
        let nodes = kids.map { child in
            makeNode(
                item: child,
                role: classify(child, parent: role, apps: apps, downloading: downloading, children: children),
                children: children,
                apps: apps,
                downloading: downloading,
                visiting: &visiting
            )
        }
        return LaunchpadNode(item: item, role: role, children: nodes)
    }

    /// Root's children are pages. A page's child with children of its own is a folder.
    /// A folder's child with children of its own is a page. An `apps` row is an app
    /// even when the bundle id is blank. Anything else on a page is a widget.
    private static func classify(
        _ item: LaunchpadItem,
        parent: LaunchpadStructuralRole,
        apps: [Int64: LaunchpadApp],
        downloading: [Int64: LaunchpadDownloading],
        children: [Int64: [LaunchpadItem]]
    ) -> LaunchpadStructuralRole {
        if apps[item.rowid] != nil { return .app }
        if downloading[item.rowid] != nil { return .downloading }
        if (children[item.rowid] ?? []).isEmpty { return .widget }
        switch parent {
        case .root, .folder:
            return .page
        case .page, .app, .downloading, .widget:
            return .folder
        }
    }

    private static func typeCodes(root: LaunchpadNode, items: [LaunchpadItem]) -> LaunchpadTypeCodes {
        var nodes: [LaunchpadNode] = []
        func walk(_ node: LaunchpadNode) {
            nodes.append(node)
            node.children.forEach(walk)
        }
        walk(root)
        var roles: [Int: Set<LaunchpadStructuralRole>] = [:]
        for node in nodes {
            roles[Int(node.item.type), default: []].insert(node.role)
        }
        var unique: [Int: LaunchpadStructuralRole] = [:]
        var mixed: [Int: [LaunchpadStructuralRole]] = [:]
        for (type, set) in roles {
            let ordered = LaunchpadStructuralRole.allCases.filter { set.contains($0) }
            if ordered.count == 1, let only = ordered.first {
                unique[type] = only
            } else {
                mixed[type] = ordered
            }
        }
        let treeIDs = Set(nodes.map(\.item.rowid))
        let extra = items.filter { item in
            item.rowid != root.item.rowid && item.type == root.item.type && !treeIDs.contains(item.rowid)
        }.count
        return LaunchpadTypeCodes(roleForType: unique, mixed: mixed, extraRoots: extra)
    }
}

private func pageTiles(_ page: LaunchpadNode) -> [LaunchpadTile] {
    if page.item.uuid.hasPrefix("HOLDINGPAGE") { return [] }
    var tiles: [LaunchpadTile] = []
    for child in page.children {
        switch child.role {
        case .app:
            tiles.append(.app(child))
        case .downloading, .widget:
            tiles.append(.skip)
        case .folder:
            tiles.append(.folder(child, flatten(child)))
        case .page:
            tiles.append(contentsOf: pageTiles(child))
        case .root:
            break
        }
    }
    return tiles
}

private func flatten(_ node: LaunchpadNode) -> [LaunchpadTile] {
    var tiles: [LaunchpadTile] = []
    for child in node.children {
        if child.role == .page, child.item.uuid.hasPrefix("HOLDINGPAGE") { continue }
        switch child.role {
        case .app:
            tiles.append(.app(child))
        case .downloading, .widget:
            tiles.append(.skip)
        case .folder, .page, .root:
            tiles.append(contentsOf: flatten(child))
        }
    }
    return tiles
}

private func trimmed(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func bundleIndex(_ installed: [AppRecord]) -> [String: AppRecord] {
    var index: [String: AppRecord] = [:]
    for app in installed {
        guard let bundle = app.bundleIdentifier.map(trimmed), !bundle.isEmpty, index[bundle] == nil else { continue }
        index[bundle] = app
    }
    return index
}

private func nameIndex(_ installed: [AppRecord]) -> [String: AppRecord] {
    var index: [String: AppRecord] = [:]
    for app in installed {
        let name = trimmed(app.displayName)
        guard !name.isEmpty, index[name] == nil else { continue }
        index[name] = app
    }
    return index
}

private func nameCounts(_ installed: [AppRecord]) -> [String: Int] {
    var counts: [String: Int] = [:]
    for app in installed {
        let name = trimmed(app.displayName)
        guard !name.isEmpty else { continue }
        counts[name, default: 0] += 1
    }
    return counts
}

private func launchpadTitleCounts(in pages: [[LaunchpadTile]], apps: [Int64: LaunchpadApp]) -> [String: Int] {
    var counts: [String: Int] = [:]
    func visit(_ tile: LaunchpadTile) {
        switch tile {
        case .skip:
            break
        case .app(let node):
            guard let app = apps[node.item.rowid] else { return }
            let bundle = trimmed(app.bundleID)
            let title = trimmed(app.title)
            guard !bundle.isEmpty, !title.isEmpty else { return }
            counts[title, default: 0] += 1
        case .folder(_, let contents):
            contents.forEach(visit)
        }
    }
    for page in pages {
        page.forEach(visit)
    }
    return counts
}

private func folderID(_ node: LaunchpadNode) -> String {
    "folder.\(node.item.rowid)"
}

private func folderName(_ node: LaunchpadNode, groups: [Int64: LaunchpadGroup]) -> String {
    let raw = trimmed(groups[node.item.rowid]?.title ?? "")
    if raw.isEmpty { return AppFolder.defaultName }
    return String(raw.prefix(80))
}

private func dissolveSingleAppFolders(_ layout: Layout) -> Layout {
    var layout = layout
    var index = 0
    while index < layout.folders.count {
        let folder = layout.folders[index]
        guard folder.appIDs.count == 1 else {
            index += 1
            continue
        }
        let dissolved = FolderEditing.dissolveSingleAppFolder(layout: layout, folderID: folder.id)
        guard dissolved.revealedAppID != nil else {
            index += 1
            continue
        }
        layout = dissolved.layout
        index = 0
    }
    return layout
}
