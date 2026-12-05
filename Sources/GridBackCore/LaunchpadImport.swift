import Foundation

/// Whether the first-launch question should appear. A saved `state.json` means it never does.
public enum LaunchpadImportPrompt {
    public static func shouldOffer(stateFileExists: Bool, appsImported: Int) -> Bool {
        !stateFileExists && appsImported > 0
    }

    public static func message(pages: Int, folders: Int, apps: Int) -> String {
        "Found your old Launchpad layout: \(pages) pages, \(folders) folders, \(apps) apps still installed."
    }
}

/// Why Settings cannot import a Launchpad layout.
public enum LaunchpadImportBlock: Equatable, Sendable {
    case noDatabase
    case nothingInstalled

    public var reason: String {
        switch self {
        case .noDatabase:
            return "No old Launchpad layout was found on this Mac."
        case .nothingInstalled:
            return "None of the apps in that layout are still installed."
        }
    }
}

/// Settings enables the import button only when a layout has at least one installed app.
public enum LaunchpadImportAvailability: Equatable, Sendable {
    case unchecked
    case ready
    case blocked(LaunchpadImportBlock)

    public var reason: String? {
        if case .blocked(let block) = self { return block.reason }
        return nil
    }
}

/// Reads a Launchpad database and converts it. Missing or unreadable files produce no plan.
public enum LaunchpadImport {
    public static func plan(at databaseURL: URL, installed: [AppRecord], metrics: GridMetrics) -> LaunchpadImportPlan? {
        guard let snapshot = LaunchpadDatabaseReader.read(from: databaseURL) else { return nil }
        return LaunchpadLayoutConverter.convert(snapshot: snapshot, installed: installed, metrics: metrics)
    }

    public static func availability(
        at databaseURL: URL?,
        installed: [AppRecord],
        metrics: GridMetrics
    ) -> LaunchpadImportAvailability {
        guard let databaseURL, let plan = plan(at: databaseURL, installed: installed, metrics: metrics) else {
            return .blocked(.noDatabase)
        }
        if plan.appsImported == 0 {
            return .blocked(.nothingInstalled)
        }
        return .ready
    }
}
