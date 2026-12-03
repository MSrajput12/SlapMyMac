import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

@MainActor
final class TriggerCoordinatorTests: XCTestCase {
    func testNoActiveVoice() async throws {
        let h = try Harness()
        try h.addVoices(select: false)
        XCTAssertEqual(h.coordinator.trigger(.test), .noActiveVoice)
        XCTAssertTrue(h.player.played.isEmpty)
    }

    func testPlaysOnlyTheActiveVoiceAtTheSavedVolume() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        try h.library.setActive(items[1].id)
        h.settings.update { $0.volume = 0.25 }
        XCTAssertEqual(h.coordinator.trigger(.detection), .played(items[1].id))
        XCTAssertEqual(h.player.played, [items[1].id])
        XCTAssertEqual(h.player.volumes, [0.25])
    }

    func testNeverOverlapsAndHonoursCooldown() async throws {
        let h = try Harness()
        let item = try h.addVoices()[0]
        XCTAssertEqual(h.coordinator.trigger(.detection), .played(item.id))
        XCTAssertEqual(h.coordinator.trigger(.detection), .alreadyPlaying)
        h.player.finish()
        h.scheduler.now += 1
        XCTAssertEqual(h.coordinator.trigger(.test), .coolingDown)
        h.scheduler.now += 0.6
        XCTAssertEqual(h.coordinator.trigger(.test), .played(item.id))
        XCTAssertEqual(h.player.played.count, 2)
    }

    func testManualPlayAndPreviewReplaceAudio() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        h.coordinator.trigger(.manual)
        XCTAssertEqual(h.coordinator.preview(items[1].id), .played(items[1].id))
        XCTAssertEqual(h.coordinator.trigger(.manual), .played(items[0].id))
        XCTAssertEqual(h.library.activeID, items[0].id, "Preview does not change the selection")
    }

    func testDetectionIsMutedDuringPlaybackAndShortlyAfter() async throws {
        let h = try Harness()
        try h.addVoices()
        XCTAssertFalse(h.coordinator.isDetectionSuppressed)
        h.coordinator.trigger(.manual)
        XCTAssertTrue(h.coordinator.isDetectionSuppressed)
        h.player.finish()
        XCTAssertTrue(h.coordinator.isDetectionSuppressed)
        h.scheduler.now += TriggerCoordinator.echoGuard + 0.01
        XCTAssertFalse(h.coordinator.isDetectionSuppressed)
    }

    func testPlaybackFailureIsReportedAndDoesNotStartCooldown() async throws {
        let h = try Harness()
        let item = try h.addVoices()[0]
        h.player.shouldFail = true
        XCTAssertEqual(h.coordinator.trigger(.detection), .failed)
        XCTAssertNotNil(h.coordinator.lastPlaybackError)
        XCTAssertNotNil(h.diagnostics.lastError)
        h.player.shouldFail = false
        XCTAssertEqual(h.coordinator.trigger(.detection), .played(item.id))
        XCTAssertNil(h.coordinator.lastPlaybackError)
    }
}

@MainActor
final class SettingsAndDiagnosticsTests: XCTestCase {
    func testDefaults() async {
        let settings = SettingsManager(storage: MemoryStorage()).settings
        XCTAssertFalse(settings.detectionEnabled, "Microphone use is opt-in")
        XCTAssertTrue(settings.monitoringEnabled)
        XCTAssertTrue(settings.startMonitoringAutomatically)
        XCTAssertEqual(settings.detection, .default)
    }

    func testSettingsPersist() async {
        let storage = MemoryStorage()
        let first = SettingsManager(storage: storage)
        first.update {
            $0.volume = 0.3
            $0.monitoringEnabled = false
            $0.launchAtLoginRequested = true
            $0.detection.sensitivity = 0.9
            $0.detection.cooldown = 4
            $0.detection.mode = .strict
            $0.appearance = .dark
            $0.menuBarIcon = .symbol
        }
        XCTAssertEqual(SettingsManager(storage: storage).settings, first.settings)
    }

    func testUpdateClampsValuesAndNotifiesOnlyOnChange() async {
        let manager = SettingsManager(storage: MemoryStorage())
        var changes = 0
        manager.onChange = { changes += 1 }
        manager.update { $0.volume = 7 }
        XCTAssertEqual(manager.settings.volume, 1)
        manager.update { $0.volume = 1 }
        XCTAssertEqual(changes, 1)
    }

    func testDamagedAndPartialSettings() async {
        let storage = MemoryStorage()
        storage.setData(Data("garbage".utf8), forKey: SettingsManager.storageKey)
        let damaged = SettingsManager(storage: storage)
        XCTAssertTrue(damaged.recoveredFromCorruption)
        XCTAssertEqual(damaged.settings, AppSettings())
        storage.setData(Data(#"{"volume":0.4,"appearance":"purple"}"#.utf8),
                        forKey: SettingsManager.storageKey)
        let partial = SettingsManager(storage: storage)
        XCTAssertEqual(partial.settings.volume, 0.4)
        XCTAssertEqual(partial.settings.appearance, .system)
    }

    func testLogRedactsPathsNamesAndEmail() async {
        let log = DiagnosticsManager(fileURL: nil)
        log.log("Failed for /Users/someone/Music/My Secret.mp3", category: "x")
        log.log("Mail person@example.com about “Private Voice”", category: "x")
        let report = log.report(status: [("Path", "file:///Users/someone/a b.wav")])
        for secret in ["someone", "Secret", "person@example.com", "Private Voice", "a b.wav"] {
            XCTAssertFalse(report.contains(secret), secret)
        }
    }

    func testErrorsAreLoggedWithoutFileNames() async {
        let log = DiagnosticsManager(fileURL: nil)
        let error = NSError(domain: "TestDomain", code: 42,
                            userInfo: [NSLocalizedDescriptionKey: "Cannot open holiday.mp3"])
        log.record(error, doing: "Opening", category: "x")
        XCTAssertEqual(log.lastError?.message, "Opening failed (TestDomain code 42)")
    }

    func testLogIsCappedPersistedAndClearable() async throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("log.json")
        let log = DiagnosticsManager(fileURL: url)
        for i in 0..<(DiagnosticsManager.capacity + 20) {
            log.log("event \(i)", category: "x")
        }
        log.log("problem", level: .error, category: "x")
        XCTAssertEqual(log.entries.count, DiagnosticsManager.capacity)
        let reopened = DiagnosticsManager(fileURL: url)
        XCTAssertEqual(reopened.entries.count, DiagnosticsManager.capacity)
        XCTAssertEqual(reopened.lastError?.message, "problem")
        reopened.clear()
        XCTAssertTrue(DiagnosticsManager(fileURL: url).entries.isEmpty)
    }
}
