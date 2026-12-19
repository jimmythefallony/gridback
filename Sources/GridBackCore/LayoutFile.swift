import Foundation

/// A layout file you can keep, or move to another Mac.
///
/// Version 1 is JSON with `format` `"gridback-layout"`. Pages are in order.
/// An app is `bundleIdentifier` and `name`, plus `path` when it has no bundle
/// identifier. A folder tile is `{ "folder": id }`, and that id is listed
/// under `folders` with its apps in order. Names are kept so a missing app
/// can be named on a Mac that doesn't have it.
public enum LayoutFile {
    public static let formatIdentifier = "gridback-layout"
    public static let currentVersion = 1
    /// Suggested file name for the save panel.
    public static let suggestedFilename = "GridBack-layout.json"

    /// The layout as a file, using each app's bundle identifier and display name.
    public static func capture(layout: Layout, apps: [AppRecord]) -> LayoutDocument {
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let foldersByID = Dictionary(layout.folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pages: [[LayoutFileItem]] = []
        var folders: [LayoutFileFolder] = []
        var emittedFolders = Set<String>()

        for page in layout.pages {
            var items: [LayoutFileItem] = []
            for item in page {
                switch item {
                case .app(let raw):
                    guard let app = recordedApp(raw, apps: byID) else { continue }
                    items.append(.app(app))
                case .folder(let raw):
                    let id = trimmed(raw) ?? ""
                    guard !id.isEmpty, let folder = foldersByID[id] else { continue }
                    let apps = folder.appIDs.compactMap { recordedApp($0, apps: byID) }
                    guard !apps.isEmpty else { continue }
                    if emittedFolders.insert(id).inserted {
                        let name = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        folders.append(LayoutFileFolder(id: id, name: name, apps: apps))
                    }
                    items.append(.folder(id))
                }
            }
            if !items.isEmpty {
                pages.append(items)
            }
        }
        return LayoutDocument(pages: pages, folders: folders)
    }

    public static func encode(_ document: LayoutDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        do {
            return try encoder.encode(document)
        } catch {
            throw LayoutFileError.unreadable
        }
    }

    public static func decode(_ data: Data) throws -> LayoutDocument {
        let object = try jsonObject(from: data)
        guard let format = object["format"] as? String, format == formatIdentifier else {
            throw LayoutFileError.notALayout
        }
        guard let version = integerValue(object["version"]) else {
            throw LayoutFileError.unreadable
        }
        guard version == currentVersion else {
            throw LayoutFileError.unsupportedVersion(version)
        }
        do {
            return try JSONDecoder().decode(LayoutDocument.self, from: data)
        } catch {
            throw LayoutFileError.unreadable
        }
    }

    /// Matches the file to apps installed now. Pages, folders, and order stay
    /// for apps that match. Apps installed here that are not in the file are
    /// appended, the same way a Launchpad import keeps them.
    public static func restore(
        _ data: Data,
        installed: [AppRecord],
        metrics: GridMetrics
    ) throws -> LayoutRestoreResult {
        try restore(try decode(data), installed: installed, metrics: metrics)
    }

    public static func restore(
        _ document: LayoutDocument,
        installed: [AppRecord],
        metrics: GridMetrics
    ) throws -> LayoutRestoreResult {
        let foldersByID = try folderIndex(document.folders)
        let sourceNames = try sourceNameCounts(in: document, folders: foldersByID)
        var matcher = LayoutFileMatcher(installed: installed, sourceNameCounts: sourceNames)

        var pages: [[GridItem]] = []
        var folders: [AppFolder] = []
        var seenFolderTiles = Set<String>()
        var missing: [LayoutFileApp] = []
        var missingKeys = Set<String>()

        func noteMissing(_ app: LayoutFileApp) {
            let key = [
                trimmed(app.bundleIdentifier) ?? "",
                trimmed(app.name) ?? "",
                trimmed(app.path) ?? ""
            ].joined(separator: "\u{1}")
            guard missingKeys.insert(key).inserted else { return }
            missing.append(app)
        }

        for page in document.pages {
            var built: [GridItem] = []
            for item in page {
                switch item {
                case .app(let app):
                    switch matcher.claim(app) {
                    case .placed(let id):
                        built.append(.app(id))
                    case .duplicate:
                        break
                    case .missing:
                        noteMissing(app)
                    }
                case .folder(let rawID):
                    let id = trimmed(rawID) ?? ""
                    guard let folder = foldersByID[id] else {
                        throw LayoutFileError.unreadable
                    }
                    guard seenFolderTiles.insert(id).inserted else { continue }
                    var ids: [String] = []
                    for app in folder.apps {
                        switch matcher.claim(app) {
                        case .placed(let appID):
                            ids.append(appID)
                        case .duplicate:
                            break
                        case .missing:
                            noteMissing(app)
                        }
                    }
                    guard !ids.isEmpty else { continue }
                    folders.append(AppFolder(id: id, name: folder.name, appIDs: ids))
                    built.append(.folder(id))
                }
            }
            if !built.isEmpty {
                pages.append(built)
            }
        }

        let matched = LayoutEditor.repair(
            Layout(pages: pages, folders: folders, metrics: metrics)
        )
        let restoredIDs = Set(matched.orderedIDs)
        let layout = LayoutEditor.repair(
            LayoutEditor.merge(existing: matched, discovered: installed)
        )
        let keptOtherApps = layout.orderedIDs.contains { !restoredIDs.contains($0) }
        let missingNames = labels(for: missing)
        return LayoutRestoreResult(
            layout: layout,
            restoredAppCount: matched.orderedIDs.count,
            missingAppNames: missingNames,
            title: "Layout restored",
            detail: summary(restored: matched.orderedIDs.count, missing: missingNames, keptOtherApps: keptOtherApps)
        )
    }
}

public struct LayoutDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var pages: [[LayoutFileItem]]
    public var folders: [LayoutFileFolder]

    public init(
        format: String = LayoutFile.formatIdentifier,
        version: Int = LayoutFile.currentVersion,
        pages: [[LayoutFileItem]],
        folders: [LayoutFileFolder]
    ) {
        self.format = format
        self.version = version
        self.pages = pages
        self.folders = folders
    }

    private enum CodingKeys: String, CodingKey {
        case format, version, pages, folders
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        version = try container.decode(Int.self, forKey: .version)
        pages = try container.decode([[LayoutFileItem]].self, forKey: .pages)
        folders = try container.decodeIfPresent([LayoutFileFolder].self, forKey: .folders) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(format, forKey: .format)
        try container.encode(version, forKey: .version)
        try container.encode(pages, forKey: .pages)
        try container.encode(folders, forKey: .folders)
    }
}

public enum LayoutFileItem: Codable, Equatable, Sendable {
    case app(LayoutFileApp)
    case folder(String)

    private enum FolderKey: String, CodingKey {
        case folder
    }

    public init(from decoder: Decoder) throws {
        if let keyed = try? decoder.container(keyedBy: FolderKey.self),
           keyed.contains(.folder) {
            let id = try keyed.decode(String.self, forKey: .folder)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else {
                throw DecodingError.dataCorruptedError(
                    forKey: .folder,
                    in: keyed,
                    debugDescription: "empty folder id"
                )
            }
            self = .folder(id)
            return
        }
        self = .app(try LayoutFileApp(from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .app(let app):
            try app.encode(to: encoder)
        case .folder(let id):
            var container = encoder.container(keyedBy: FolderKey.self)
            try container.encode(id, forKey: .folder)
        }
    }
}

public struct LayoutFileApp: Codable, Equatable, Sendable {
    public var bundleIdentifier: String?
    public var name: String
    public var path: String?

    public init(bundleIdentifier: String?, name: String, path: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.path = path
    }

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier, name, path
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try Self.optionalString(container, .bundleIdentifier)
        if container.contains(.name), try container.decodeNil(forKey: .name) == false {
            name = try container.decode(String.self, forKey: .name)
        } else {
            name = ""
        }
        path = try Self.optionalString(container, .path)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(bundleIdentifier, forKey: .bundleIdentifier)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(path, forKey: .path)
    }

    private static func optionalString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) throws -> String? {
        guard container.contains(key) else { return nil }
        if try container.decodeNil(forKey: key) { return nil }
        return try container.decode(String.self, forKey: key)
    }
}

public struct LayoutFileFolder: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var apps: [LayoutFileApp]

    public init(id: String, name: String, apps: [LayoutFileApp]) {
        self.id = id
        self.name = name
        self.apps = apps
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, apps
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(String.self, forKey: .id)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "empty folder id")
        }
        self.id = id
        if container.contains(.name), try container.decodeNil(forKey: .name) == false {
            name = try container.decode(String.self, forKey: .name)
        } else {
            name = ""
        }
        apps = try container.decodeIfPresent([LayoutFileApp].self, forKey: .apps) ?? []
    }
}

public struct LayoutRestoreResult: Equatable, Sendable {
    public var layout: Layout
    /// Apps from the file that matched an app installed on this Mac.
    public var restoredAppCount: Int
    /// Display names of apps from the file that are not on this Mac, in file order.
    public var missingAppNames: [String]
    public var title: String
    public var detail: String
}

public enum LayoutFileError: Error, Equatable {
    case unreadable
    case notALayout
    case unsupportedVersion(Int)

    public var title: String {
        switch self {
        case .unreadable:
            return "This layout file couldn't be read."
        case .notALayout:
            return "This isn't a GridBack layout."
        case .unsupportedVersion(let version) where version > LayoutFile.currentVersion:
            return "This layout needs a newer GridBack."
        case .unsupportedVersion:
            return "This layout file isn't one GridBack can use."
        }
    }

    public var detail: String {
        switch self {
        case .unsupportedVersion(let version) where version > LayoutFile.currentVersion:
            return "Update GridBack, then try again."
        case .unreadable, .notALayout, .unsupportedVersion:
            return "Choose a file that GridBack exported."
        }
    }
}

private func trimmed(_ value: String?) -> String? {
    guard let value else { return nil }
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
}

private func recordedApp(_ rawID: String, apps: [String: AppRecord]) -> LayoutFileApp? {
    let id = trimmed(rawID) ?? ""
    guard !id.isEmpty else { return nil }
    if let app = apps[id] {
        let name = trimmed(app.displayName)
        if let bundle = trimmed(app.bundleIdentifier) {
            return LayoutFileApp(bundleIdentifier: bundle, name: name ?? bundle, path: nil)
        }
        let path = trimmed(app.bundlePath) ?? id
        let fallback = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return LayoutFileApp(
            bundleIdentifier: nil,
            name: name ?? (fallback.isEmpty ? "Unknown app" : fallback),
            path: path
        )
    }
    if id.contains("/") {
        let fallback = URL(fileURLWithPath: id).deletingPathExtension().lastPathComponent
        return LayoutFileApp(
            bundleIdentifier: nil,
            name: fallback.isEmpty ? "Unknown app" : fallback,
            path: id
        )
    }
    return LayoutFileApp(bundleIdentifier: id, name: id, path: nil)
}

private func folderIndex(_ folders: [LayoutFileFolder]) throws -> [String: LayoutFileFolder] {
    var index: [String: LayoutFileFolder] = [:]
    for folder in folders {
        let id = trimmed(folder.id) ?? ""
        guard !id.isEmpty, index[id] == nil else {
            throw LayoutFileError.unreadable
        }
        index[id] = folder
    }
    return index
}

private func sourceNameCounts(
    in document: LayoutDocument,
    folders: [String: LayoutFileFolder]
) throws -> [String: Int] {
    var counts: [String: Int] = [:]
    var seenFolders = Set<String>()
    for page in document.pages {
        for item in page {
            switch item {
            case .app(let app):
                if let name = trimmed(app.name) {
                    counts[name, default: 0] += 1
                }
            case .folder(let rawID):
                let id = trimmed(rawID) ?? ""
                guard let folder = folders[id] else {
                    throw LayoutFileError.unreadable
                }
                guard seenFolders.insert(id).inserted else { continue }
                for app in folder.apps {
                    if let name = trimmed(app.name) {
                        counts[name, default: 0] += 1
                    }
                }
            }
        }
    }
    return counts
}

private func labels(for apps: [LayoutFileApp]) -> [String] {
    let bases = apps.map(baseLabel)
    var counts: [String: Int] = [:]
    for base in bases {
        counts[base, default: 0] += 1
    }
    return zip(apps, bases).map { app, base in
        guard counts[base, default: 0] > 1 else { return base }
        let qualifier = trimmed(app.bundleIdentifier) ?? trimmed(app.path)
        guard let qualifier, qualifier != base else { return base }
        return "\(base) (\(qualifier))"
    }
}

private func baseLabel(_ app: LayoutFileApp) -> String {
    if let name = trimmed(app.name) { return name }
    if let bundle = trimmed(app.bundleIdentifier) { return bundle }
    if let path = trimmed(app.path) {
        let base = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        if !base.isEmpty { return base }
    }
    return "Unknown app"
}

private func summary(restored: Int, missing: [String], keptOtherApps: Bool) -> String {
    var text: String
    if restored == 0 {
        if missing.isEmpty {
            text = "No apps from this file are on this Mac."
        } else if missing.count == 1 {
            text = "\(missing[0]) isn't on this Mac."
        } else {
            text = "These apps aren't on this Mac: \(listed(missing))."
        }
    } else {
        text = restored == 1 ? "1 app restored." : "\(restored) apps restored."
        if missing.count == 1 {
            text += " \(missing[0]) isn't on this Mac."
        } else if missing.count > 1 {
            text += " These apps aren't on this Mac: \(listed(missing))."
        }
    }
    if keptOtherApps {
        text += " Other apps on this Mac stay in the grid."
    }
    return text
}

private func listed(_ names: [String]) -> String {
    switch names.count {
    case 0:
        return ""
    case 1:
        return names[0]
    case 2:
        return "\(names[0]) and \(names[1])"
    default:
        return names.dropLast().joined(separator: ", ") + ", and " + (names.last ?? "")
    }
}

private enum LayoutFileClaim: Equatable {
    case placed(String)
    case duplicate
    case missing
}

/// Bundle identifier, then path, then a display name that is unique in the
/// file and unique among installed apps. The first installed app wins.
private struct LayoutFileMatcher {
    private var used = Set<String>()
    private let byBundle: [String: AppRecord]
    private let byPath: [String: AppRecord]
    private let byName: [String: AppRecord]
    private let installedNameCounts: [String: Int]
    private let sourceNameCounts: [String: Int]

    init(installed: [AppRecord], sourceNameCounts: [String: Int]) {
        var bundles: [String: AppRecord] = [:]
        var paths: [String: AppRecord] = [:]
        var names: [String: AppRecord] = [:]
        var nameCounts: [String: Int] = [:]
        for app in installed {
            if let bundle = trimmed(app.bundleIdentifier), bundles[bundle] == nil {
                bundles[bundle] = app
            }
            if let path = trimmed(app.bundlePath), paths[path] == nil {
                paths[path] = app
            }
            if app.bundleIdentifier == nil, paths[app.id] == nil {
                paths[app.id] = app
            }
            if let name = trimmed(app.displayName) {
                nameCounts[name, default: 0] += 1
                if names[name] == nil {
                    names[name] = app
                }
            }
        }
        byBundle = bundles
        byPath = paths
        byName = names
        installedNameCounts = nameCounts
        self.sourceNameCounts = sourceNameCounts
    }

    mutating func claim(_ app: LayoutFileApp) -> LayoutFileClaim {
        if let bundle = trimmed(app.bundleIdentifier) {
            if let match = byBundle[bundle] {
                return take(match.id)
            }
        }
        if let path = trimmed(app.path) {
            if let match = byPath[path] {
                return take(match.id)
            }
        }
        if let name = trimmed(app.name),
           sourceNameCounts[name] == 1,
           installedNameCounts[name] == 1,
           let match = byName[name] {
            return take(match.id)
        }
        return .missing
    }

    private mutating func take(_ id: String) -> LayoutFileClaim {
        guard used.insert(id).inserted else { return .duplicate }
        return .placed(id)
    }
}

private func jsonObject(from data: Data) throws -> [String: Any] {
    let parsed: Any
    do {
        parsed = try JSONSerialization.jsonObject(with: data)
    } catch {
        throw LayoutFileError.unreadable
    }
    guard let object = parsed as? [String: Any] else {
        throw LayoutFileError.notALayout
    }
    return object
}

/// A whole number from JSON. `0` and `1` also bridge as booleans, so a real
/// boolean is told apart by its number encoding (`c` or `B`).
private func integerValue(_ value: Any?) -> Int? {
    guard let value, !(value is NSNull) else { return nil }
    if let number = value as? NSNumber {
        let encoding = String(cString: number.objCType)
        if encoding == "c" || encoding == "B" { return nil }
        let double = number.doubleValue
        guard double.rounded() == double, double >= Double(Int.min), double <= Double(Int.max) else {
            return nil
        }
        return Int(double)
    }
    if value is Bool { return nil }
    if let int = value as? Int { return int }
    if let int64 = value as? Int64, int64 >= Int64(Int.min), int64 <= Int64(Int.max) {
        return Int(int64)
    }
    if let double = value as? Double, double.rounded() == double,
       double >= Double(Int.min), double <= Double(Int.max) {
        return Int(double)
    }
    return nil
}
