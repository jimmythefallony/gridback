import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Where the Dock keeps the Launchpad database for this user.
public enum LaunchpadDatabaseLocation {
    /// `confstr(_CS_DARWIN_USER_DIR)` plus the Dock's Launchpad database path.
    /// Nil on systems that have no per-user directory.
    public static func defaultDatabaseURL() -> URL? {
        guard let directory = userDirectory() else { return nil }
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        return URL(fileURLWithPath: prefix + "com.apple.dock.launchpad/db/db", isDirectory: false)
    }

    static func userDirectory() -> String? {
        #if canImport(Darwin)
        return darwinUserDirectory()
        #else
        return nil
        #endif
    }
}

#if canImport(Darwin)
private func darwinUserDirectory() -> String? {
    let needed = confstr(_CS_DARWIN_USER_DIR, nil, 0)
    guard needed > 1 else { return nil }
    var buffer = [CChar](repeating: 0, count: needed)
    let written = confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count)
    guard written > 1 else { return nil }
    let value = String(cString: buffer)
    return value.isEmpty ? nil : value
}
#endif
