import Foundation

public struct PersistedState: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    /// Saved name of the list of places that have already been asked.
    public static let askedLocationsKey = "askedLocations"
    /// Saved name of the places whose wallpaper read was allowed.
    public static let grantedLocationsKey = "grantedLocations"
    /// Saved name of the places macOS has already refused.
    public static let deniedLocationsKey = "deniedLocations"
    /// Saved name of the trackpad tick played when a folder drop becomes ready.
    public static let folderDropHapticKey = "folderDropHaptic"
    /// Saved name of the flag that the old Launchpad layout question was answered.
    public static let launchpadImportAskedKey = "launchpadImportAsked"
    /// Saved name of the flag that the first-run shortcut tip has been shown.
    /// Absent from files written before that tip existed.
    public static let firstRunHintShownKey = "firstRunHintShown"

    public var version: Int
    public var layout: Layout
    public var shortcut: ShortcutChord
    public var askedLocations: [WallpaperPathPlace]
    public var grantedLocations: [WallpaperPathPlace]
    public var deniedLocations: [WallpaperPathPlace]
    /// On unless a saved layout turned it off. Missing from older files, so those stay on.
    public var folderDropHaptic: Bool
    /// True after the old Launchpad layout question has been answered. Missing from older files.
    public var launchpadImportAsked: Bool
    /// Nil when an older GridBack wrote the file. False after this version has saved
    /// and the person has not closed the tip. True once they have closed it.
    public var firstRunHintShown: Bool?

    public init(
        version: Int = PersistedState.currentVersion,
        layout: Layout,
        shortcut: ShortcutChord,
        askedLocations: [WallpaperPathPlace] = [],
        grantedLocations: [WallpaperPathPlace] = [],
        deniedLocations: [WallpaperPathPlace] = [],
        folderDropHaptic: Bool = true,
        launchpadImportAsked: Bool = false,
        firstRunHintShown: Bool? = nil
    ) {
        self.version = version
        self.layout = layout
        self.shortcut = shortcut
        self.askedLocations = askedLocations
        self.grantedLocations = grantedLocations
        self.deniedLocations = deniedLocations
        self.folderDropHaptic = folderDropHaptic
        self.launchpadImportAsked = launchpadImportAsked
        self.firstRunHintShown = firstRunHintShown
    }

    public func repaired() -> PersistedState {
        let asked = FolderAccessRules.persisted(askedLocations)
        let allowed = Set(asked)
        return PersistedState(
            version: PersistedState.currentVersion,
            layout: LayoutEditor.repair(layout),
            shortcut: shortcut,
            askedLocations: asked,
            grantedLocations: FolderAccessRules.persisted(grantedLocations).filter { allowed.contains($0) },
            deniedLocations: FolderAccessRules.persisted(deniedLocations),
            folderDropHaptic: folderDropHaptic,
            launchpadImportAsked: launchpadImportAsked,
            firstRunHintShown: firstRunHintShown
        )
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case layout
        case shortcut
        case askedLocations
        case grantedLocations
        case deniedLocations
        case folderDropHaptic
        case launchpadImportAsked
        case firstRunHintShown
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        layout = try container.decode(Layout.self, forKey: .layout)
        shortcut = try container.decode(ShortcutChord.self, forKey: .shortcut)
        askedLocations = try Self.readPlaces(container, key: .askedLocations)
        grantedLocations = try Self.readPlaces(container, key: .grantedLocations)
        deniedLocations = try Self.readPlaces(container, key: .deniedLocations)
        folderDropHaptic = try container.decodeIfPresent(Bool.self, forKey: .folderDropHaptic) ?? true
        launchpadImportAsked = try container.decodeIfPresent(Bool.self, forKey: .launchpadImportAsked) ?? false
        firstRunHintShown = try container.decodeIfPresent(Bool.self, forKey: .firstRunHintShown)
    }

    /// A missing list, a null, or a value that is not a place name is ignored.
    private static func readPlaces(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> [WallpaperPathPlace] {
        guard container.contains(key) else { return [] }
        if try container.decodeNil(forKey: key) { return [] }
        let tokens = try container.decode([AskedLocationToken].self, forKey: key)
        return tokens.compactMap { $0.name.flatMap(WallpaperPathPlace.init(rawValue:)) }
    }

    private struct AskedLocationToken: Decodable {
        var name: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                name = nil
                return
            }
            if let text = try? container.decode(String.self) {
                name = text
                return
            }
            name = nil
            if (try? container.decode(Bool.self)) != nil { return }
            if (try? container.decode(Double.self)) != nil { return }
            if (try? container.decode([AskedLocationToken].self)) != nil { return }
            if (try? container.decode([String: AskedLocationToken].self)) != nil { return }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "asked location")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(layout, forKey: .layout)
        try container.encode(shortcut, forKey: .shortcut)
        try container.encode(askedLocations, forKey: .askedLocations)
        try container.encode(grantedLocations, forKey: .grantedLocations)
        try container.encode(deniedLocations, forKey: .deniedLocations)
        try container.encode(folderDropHaptic, forKey: .folderDropHaptic)
        try container.encode(launchpadImportAsked, forKey: .launchpadImportAsked)
        try container.encodeIfPresent(firstRunHintShown, forKey: .firstRunHintShown)
    }
}

public enum PersistenceError: Error, Equatable {
    case unsupportedVersion(Int)
    case unreadable(String)
}
