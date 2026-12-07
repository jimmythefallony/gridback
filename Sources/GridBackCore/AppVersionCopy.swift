import Foundation

/// The version line at the bottom of Settings.
///
/// The short version is `CFBundleShortVersionString` and the build is
/// `CFBundleVersion`, both read from the app bundle. A blank or missing
/// value is left out. Both missing yields nil, so the line stays hidden.
public enum AppVersionCopy {
    public static func line(shortVersion: String?, build: String?) -> String? {
        let shortVersion = normalized(shortVersion)
        let build = normalized(build)
        switch (shortVersion, build) {
        case let (shortVersion?, build?):
            return "Version \(shortVersion) (\(build))"
        case let (shortVersion?, nil):
            return "Version \(shortVersion)"
        case let (nil, build?):
            return "Version \(build)"
        case (nil, nil):
            return nil
        }
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
