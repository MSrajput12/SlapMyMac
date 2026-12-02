import Foundation

/// Carries settings and the audio library over from the app's earlier name, SlapVoice.
/// Old data is copied, never moved or deleted.
@MainActor
public enum LegacyMigration {
    public static let appName = "SlapVoice"
    public static let bundleIdentifier = "com.slapvoice.SlapVoice"
    public static let settingsKey = "SlapVoice.settings.v1"

    /// Copies the old settings if this app has none yet. `old` is the old app's
    /// preferences domain. Returns true if settings were copied.
    @discardableResult
    public static func migrateSettings(from old: [String: Any]?, into storage: KeyValueStorage) -> Bool {
        guard storage.data(forKey: SettingsManager.storageKey) == nil,
              let data = old?[settingsKey] as? Data,
              var settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return false }
        // The login item belonged to the old app and has to be turned on again.
        settings.launchAtLoginRequested = false
        // Show the window once, as for any newly installed app.
        settings.hasLaunchedBefore = false
        guard let encoded = try? JSONEncoder().encode(settings) else { return false }
        storage.setData(encoded, forKey: SettingsManager.storageKey)
        return true
    }

    /// Copies a folder to its new place unless something is already there. It appears
    /// under the new name only once the copy is complete, so a failure can be retried.
    @discardableResult
    public static func migrateFolder(from old: URL, to new: URL) throws -> Bool {
        let files = FileManager.default
        guard !files.fileExists(atPath: new.path), files.fileExists(atPath: old.path) else { return false }
        let parent = new.deletingLastPathComponent()
        let partial = parent.appendingPathComponent(new.lastPathComponent + ".migrating")
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        try? files.removeItem(at: partial)
        do {
            try files.copyItem(at: old, to: partial)
            try files.moveItem(at: partial, to: new)
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
        return true
    }
}
