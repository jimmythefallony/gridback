import Foundation

/// Chooses the folder that holds `state.json`.
///
/// Debug builds may pass `allowsOverride: true` so a test can point that file
/// at a temporary folder. A release build passes `false`, and this then
/// ignores the environment.
public enum StateDirectory {
    /// Read only when `allowsOverride` is true.
    public static let overrideEnvironmentKey = "GRIDBACK_STATE_DIRECTORY"

    public static func resolve(standard: URL, environment: [String: String], allowsOverride: Bool) -> URL {
        guard allowsOverride else { return standard }
        guard let raw = environment[overrideEnvironmentKey] else { return standard }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return standard }
        return URL(fileURLWithPath: trimmed, isDirectory: true)
    }
}
