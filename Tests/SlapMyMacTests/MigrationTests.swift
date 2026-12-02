import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

@MainActor
final class LegacyMigrationTests: XCTestCase {
    private func oldDomain(_ change: (inout AppSettings) -> Void) throws -> [String: Any] {
        var settings = AppSettings()
        change(&settings)
        return [LegacyMigration.settingsKey: try JSONEncoder().encode(settings)]
    }

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SlapMyMacMigration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testSettingsAreCopiedOnceWithoutTheOldLoginItem() async throws {
        let old = try oldDomain {
            $0.detectionCount = 7
            $0.detectionEnabled = true
            $0.launchAtLoginRequested = true
            $0.hasLaunchedBefore = true
        }
        let storage = MemoryStorage()
        XCTAssertTrue(LegacyMigration.migrateSettings(from: old, into: storage))
        let settings = SettingsManager(storage: storage).settings
        XCTAssertEqual(settings.detectionCount, 7)
        XCTAssertTrue(settings.detectionEnabled)
        XCTAssertFalse(settings.launchAtLoginRequested)
        XCTAssertFalse(settings.hasLaunchedBefore)
        let newer = try oldDomain { $0.detectionCount = 99 }
        XCTAssertFalse(LegacyMigration.migrateSettings(from: newer, into: storage))
        XCTAssertEqual(SettingsManager(storage: storage).settings.detectionCount, 7)
    }

    func testMissingOrDamagedOldSettingsAreIgnored() async {
        let storage = MemoryStorage()
        XCTAssertFalse(LegacyMigration.migrateSettings(from: nil, into: storage))
        let damaged: [String: Any] = [LegacyMigration.settingsKey: Data("nonsense".utf8)]
        XCTAssertFalse(LegacyMigration.migrateSettings(from: damaged, into: storage))
        XCTAssertNil(storage.data(forKey: SettingsManager.storageKey))
    }

    func testLibraryIsCopiedAndTheOriginalKept() async throws {
        let base = try temporaryFolder()
        let old = base.appendingPathComponent("SlapVoice/Library", isDirectory: true)
        let new = base.appendingPathComponent("Slap My Mac/Library", isDirectory: true)
        try FileManager.default.createDirectory(
            at: old.appendingPathComponent("Audio"), withIntermediateDirectories: true)
        try Data("voice".utf8).write(to: old.appendingPathComponent("Audio/a.wav"))

        XCTAssertTrue(try LegacyMigration.migrateFolder(from: old, to: new))
        XCTAssertEqual(try Data(contentsOf: new.appendingPathComponent("Audio/a.wav")), Data("voice".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent("Audio/a.wav").path))
        // An existing new library is never overwritten.
        try Data("changed".utf8).write(to: old.appendingPathComponent("Audio/a.wav"))
        XCTAssertFalse(try LegacyMigration.migrateFolder(from: old, to: new))
        XCTAssertEqual(try Data(contentsOf: new.appendingPathComponent("Audio/a.wav")), Data("voice".utf8))
    }

    func testNothingHappensWithoutAnOldLibrary() async throws {
        let base = try temporaryFolder()
        let new = base.appendingPathComponent("new/Library")
        XCTAssertFalse(try LegacyMigration.migrateFolder(from: base.appendingPathComponent("none"), to: new))
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
    }
}
