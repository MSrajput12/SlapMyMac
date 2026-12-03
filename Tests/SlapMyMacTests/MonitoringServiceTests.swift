import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

@MainActor
final class MonitoringServiceTests: XCTestCase {
    private func running(voices: Bool = true) throws -> Harness {
        let h = try Harness()
        if voices { try h.addVoices() }
        h.monitoring.start()
        return h
    }

    private func wake(_ h: Harness) {
        h.monitoring.systemDidWake()
        h.scheduler.advance(MonitoringService.wakeDelay)
    }

    // MARK: Launch and permission

    func testStartsAtLaunch() async throws {
        let h = try running()
        XCTAssertEqual(h.monitoring.status, .active)
        XCTAssertEqual(h.source.startCount, 1)
    }

    func testDoesNotTouchMicrophoneUntilOptedIn() async throws {
        let h = try Harness(detectionOn: false)
        h.permission.status = .notDetermined
        h.monitoring.start()
        XCTAssertEqual(h.monitoring.status, .methodDisabled)
        XCTAssertEqual(h.permission.requestCount, 0)
        XCTAssertEqual(h.source.startCount, 0)
        h.monitoring.setDetectionEnabled(true)
        XCTAssertEqual(h.permission.requestCount, 1)
        XCTAssertEqual(h.source.startCount, 0)
        h.permission.respond()
        XCTAssertEqual(h.monitoring.status, .active)
    }

    func testAsksForPermissionOnlyOnceWhileWaiting() async throws {
        let h = try Harness()
        h.permission.status = .notDetermined
        h.monitoring.start()
        h.monitoring.reconcile()
        h.monitoring.checkHealth()
        XCTAssertEqual(h.permission.requestCount, 1)
        XCTAssertEqual(h.monitoring.status, .needsPermission)
    }

    func testDeniedPermissionThenGrantedInSystemSettings() async throws {
        let h = try Harness()
        h.permission.status = .notDetermined
        h.permission.answer = .denied
        h.monitoring.start()
        h.permission.respond()
        XCTAssertEqual(h.monitoring.status, .permissionDenied)
        XCTAssertEqual(h.source.startCount, 0)
        h.permission.status = .granted
        h.monitoring.checkHealth()
        XCTAssertEqual(h.monitoring.status, .active)
    }

    func testRevokedPermissionStopsDetection() async throws {
        let h = try running()
        h.permission.status = .denied
        h.monitoring.checkHealth()
        XCTAssertFalse(h.source.isRunning)
        XCTAssertEqual(h.monitoring.status, .permissionDenied)
    }

    func testAutomaticStartDisabledLaunchesSwitchedOff() async throws {
        let h = try Harness()
        h.settings.update { $0.startMonitoringAutomatically = false }
        h.monitoring.start()
        XCTAssertEqual(h.monitoring.status, .off)
        XCTAssertFalse(h.source.isRunning)
    }

    func testSavedOffPreferenceIsRespected() async throws {
        let h = try Harness()
        h.settings.update { $0.monitoringEnabled = false }
        h.monitoring.start()
        XCTAssertEqual(h.monitoring.status, .off)
    }

    // MARK: Controls

    func testOnOffPauseResume() async throws {
        let h = try running()
        h.monitoring.pause()
        XCTAssertEqual(h.monitoring.status, .paused)
        XCTAssertFalse(h.source.isRunning)
        h.monitoring.resume()
        XCTAssertEqual(h.monitoring.status, .active)
        h.monitoring.stop()
        XCTAssertEqual(h.monitoring.status, .off)
        XCTAssertFalse(h.settings.settings.monitoringEnabled)
        h.monitoring.setEnabled(true)
        XCTAssertEqual(h.monitoring.status, .active)
    }

    func testRepeatedCallsNeverCreateDuplicateSessions() async throws {
        let h = try running()
        for _ in 0..<10 {
            h.monitoring.setEnabled(true)
            h.monitoring.reconcile()
            h.monitoring.resume()
            h.monitoring.retryNow()
            h.monitoring.settingsDidChange()
        }
        XCTAssertEqual(h.source.startCount, 1)
        XCTAssertEqual(h.source.startsWhileRunning, 0)
        XCTAssertEqual(h.scheduler.pendingCount, 0)
    }

    func testShutdownReleasesEverythingAndStartRestarts() async throws {
        let h = try running()
        h.monitoring.systemDidWake()
        h.monitoring.shutdown()
        XCTAssertFalse(h.source.isRunning)
        XCTAssertEqual(h.scheduler.pendingCount, 0)
        h.monitoring.reconcile()
        XCTAssertFalse(h.source.isRunning)
    }

    func testChangedSettingsReachTheRunningDetector() async throws {
        let h = try running()
        h.settings.update { $0.detection.sensitivity = 0.9 }
        h.monitoring.settingsDidChange()
        XCTAssertEqual(h.source.appliedSettings?.sensitivity, 0.9)
    }

    // MARK: Sleep and wake

    func testSleepStopsAndWakeRestoresOnce() async throws {
        let h = try running()
        let voice = h.library.activeID
        h.settings.update {
            $0.detection.sensitivity = 0.7
            $0.detection.cooldown = 3
        }
        h.monitoring.systemWillSleep()
        XCTAssertFalse(h.source.isRunning)
        XCTAssertEqual(h.monitoring.status, .suspended(.systemSleep))
        h.monitoring.systemDidWake()
        XCTAssertEqual(h.monitoring.status, .suspended(.waking))
        h.monitoring.checkHealth()
        XCTAssertFalse(h.source.isRunning, "Waits for audio hardware")
        h.scheduler.advance(MonitoringService.wakeDelay)
        XCTAssertEqual(h.monitoring.status, .active)
        XCTAssertEqual(h.source.startCount, 2)
        XCTAssertEqual(h.source.appliedSettings?.sensitivity, 0.7)
        XCTAssertEqual(h.source.appliedSettings?.cooldown, 3)
        XCTAssertEqual(h.library.activeID, voice)
        XCTAssertTrue(h.monitoring.lastRecovery?.hasPrefix("Recovered after wake") == true)
    }

    func testRepeatedWakeNoticesStartOnlyOnce() async throws {
        let h = try running()
        h.monitoring.systemWillSleep()
        h.monitoring.systemDidWake()
        h.monitoring.systemDidWake()
        h.monitoring.systemDidWake()
        h.scheduler.advance(60)
        XCTAssertEqual(h.source.startCount, 2)
        XCTAssertEqual(h.source.startsWhileRunning, 0)
        XCTAssertEqual(h.scheduler.pendingCount, 0)
    }

    func testSleepingAgainBeforeRecoveryCancelsIt() async throws {
        let h = try running()
        h.monitoring.systemWillSleep()
        h.monitoring.systemDidWake()
        h.monitoring.systemWillSleep()
        h.scheduler.advance(60)
        XCTAssertFalse(h.source.isRunning)
        wake(h)
        XCTAssertTrue(h.source.isRunning)
    }

    func testWakeDoesNotOverrideOffOrPaused() async throws {
        let off = try running()
        off.monitoring.setEnabled(false)
        off.monitoring.systemWillSleep()
        wake(off)
        XCTAssertEqual(off.monitoring.status, .off)

        let paused = try running()
        paused.monitoring.pause()
        paused.monitoring.systemWillSleep()
        wake(paused)
        XCTAssertEqual(paused.monitoring.status, .paused)
        XCTAssertFalse(paused.source.isRunning)
    }

    func testRetriesWhenAudioIsNotReadyAfterWake() async throws {
        let h = try running()
        h.monitoring.systemWillSleep()
        h.source.failuresRemaining = 2
        wake(h)
        XCTAssertEqual(h.monitoring.status, .retrying(attempt: 1))
        h.monitoring.reconcile()
        XCTAssertEqual(h.scheduler.pendingCount, 1, "Only one retry may be pending")
        h.scheduler.advance(1)
        XCTAssertEqual(h.monitoring.status, .retrying(attempt: 2))
        h.scheduler.advance(2)
        XCTAssertEqual(h.monitoring.status, .active)
        XCTAssertTrue(h.monitoring.lastRecovery?.hasPrefix("Recovered") == true)
    }

    func testGivesUpAfterAllRetriesAndCanBeRetriedByHand() async throws {
        let h = try Harness()
        h.source.failuresRemaining = 100
        h.monitoring.start()
        h.scheduler.advance(120)
        XCTAssertEqual(h.monitoring.status, .failed)
        XCTAssertEqual(h.source.failuresRemaining, 100 - 1 - MonitoringService.retryDelays.count)
        h.monitoring.checkHealth()
        h.monitoring.reconcile()
        XCTAssertEqual(h.scheduler.pendingCount, 0)
        h.source.failuresRemaining = 0
        h.monitoring.retryNow()
        XCTAssertEqual(h.monitoring.status, .active)
    }

    func testDisplaySleepAndSessionSwitch() async throws {
        let h = try running()
        h.monitoring.displayDidSleep()
        XCTAssertFalse(h.source.isRunning)
        h.monitoring.sessionDidResignActive()
        h.monitoring.displayDidWake()
        XCTAssertEqual(h.monitoring.status, .suspended(.inactiveSession))
        h.monitoring.sessionDidBecomeActive()
        XCTAssertEqual(h.monitoring.status, .active)
    }

    func testDisplaySleepSettingCanBeDisabled() async throws {
        let h = try running()
        h.settings.update { $0.pauseWhenDisplaySleeps = false }
        h.monitoring.displayDidSleep()
        XCTAssertTrue(h.source.isRunning)
    }

    func testSystemWakeClearsStaleDisplaySleep() async throws {
        let h = try running()
        h.monitoring.displayDidSleep()
        h.monitoring.systemWillSleep()
        wake(h)
        XCTAssertEqual(h.monitoring.status, .active)
    }

    // MARK: Hardware trouble

    func testStalledInputIsRestarted() async throws {
        let h = try running()
        h.scheduler.now += MonitoringService.stallTimeout + 1
        h.monitoring.checkHealth()
        XCTAssertFalse(h.source.isRunning)
        h.scheduler.advance(1)
        XCTAssertEqual(h.source.startCount, 2)
    }

    func testHealthyInputIsLeftAlone() async throws {
        let h = try running()
        for _ in 0..<20 {
            h.scheduler.now += 2
            h.source.lastDataTime = h.scheduler.now
            h.monitoring.checkHealth()
        }
        XCTAssertEqual(h.source.startCount, 1)
        XCTAssertEqual(h.source.stopCount, 0)
    }

    func testDeviceChangeRestartsDetection() async throws {
        let h = try running()
        h.source.onInterrupted?()
        h.source.onInterrupted?()
        XCTAssertEqual(h.scheduler.pendingCount, 1)
        h.scheduler.advance(1)
        XCTAssertEqual(h.source.startCount, 2)
        XCTAssertEqual(h.monitoring.status, .active)
    }

    // MARK: Detections

    func testImpactPlaysOnceAndIsCounted() async throws {
        let h = try running()
        h.hit()
        h.hit()
        XCTAssertEqual(h.player.played.count, 1)
        XCTAssertEqual(h.settings.settings.detectionCount, 1)
        XCTAssertNotNil(h.settings.settings.lastDetection)
        XCTAssertEqual(h.monitoring.lastDisposition, .ignoredDuringPlayback)
    }

    func testReplayAfterCooldown() async throws {
        let h = try running()
        h.hit()
        h.player.finish()
        h.scheduler.now += 2
        h.hit()
        XCTAssertEqual(h.player.played.count, 2)
        XCTAssertEqual(h.settings.settings.detectionCount, 2)
    }

    func testHitDuringCooldownIsNotCounted() async throws {
        let h = try running()
        h.settings.update { $0.detection.cooldown = 5 }
        h.hit()
        h.player.finish()
        h.scheduler.now += 1
        h.hit()
        XCTAssertEqual(h.monitoring.lastDisposition, .triggered(.coolingDown))
        XCTAssertEqual(h.settings.settings.detectionCount, 1)
    }

    func testTypingAndClickingAreIgnored() async throws {
        let h = try running()
        h.input.seconds = 0.2
        h.hit()
        XCTAssertTrue(h.player.played.isEmpty)
        XCTAssertEqual(h.monitoring.lastDisposition, .rejected(.userInput))
        XCTAssertEqual(h.monitoring.rejectedCount, 1)
        h.settings.update { $0.detection.ignoreWhileTyping = false }
        h.hit()
        XCTAssertEqual(h.player.played.count, 1)
    }

    func testRejectedSoundsNeverPlay() async throws {
        let h = try running()
        h.hit(candidate(rejection: .sustainedSound))
        XCTAssertTrue(h.player.played.isEmpty)
        XCTAssertEqual(h.settings.settings.detectionCount, 0)
    }

    func testLateEventsAfterStopAreDropped() async throws {
        let h = try running()
        h.monitoring.pause()
        h.hit()
        XCTAssertTrue(h.player.played.isEmpty)
        XCTAssertNil(h.monitoring.lastDisposition)
    }

    func testListeningTestNeverPlaysAndWorksWhileOff() async throws {
        let h = try running()
        h.monitoring.setEnabled(false)
        h.monitoring.setListeningTest(true)
        XCTAssertTrue(h.source.isRunning)
        h.hit()
        XCTAssertTrue(h.player.played.isEmpty)
        XCTAssertEqual(h.monitoring.lastDisposition, .testOnly)
        h.monitoring.setListeningTest(false)
        XCTAssertFalse(h.source.isRunning)
    }

    func testCalibrationCollectsWithoutPlayingThenApplies() async throws {
        let h = try running()
        h.monitoring.startCalibration()
        XCTAssertEqual(h.source.appliedSettings?.falseTriggerReduction, false)
        XCTAssertEqual(h.source.appliedSettings?.thresholdDB, -45)
        for _ in 0..<CalibrationSession.requiredSamples { h.hit(candidate(peak: -10, rise: 30)) }
        XCTAssertTrue(h.player.played.isEmpty)
        XCTAssertEqual(h.monitoring.calibration?.isComplete, true)
        h.monitoring.applyCalibration()
        XCTAssertNil(h.monitoring.calibration)
        XCTAssertEqual(h.settings.settings.detection.thresholdDB, -14)
        XCTAssertEqual(h.source.appliedSettings, h.settings.settings.detection)
        XCTAssertEqual(h.settings.settings.detectionCount, 0)
    }

    func testSleepCancelsInteractiveTests() async throws {
        let h = try running()
        h.monitoring.startCalibration()
        h.monitoring.setListeningTest(true)
        h.monitoring.systemWillSleep()
        XCTAssertNil(h.monitoring.calibration)
        XCTAssertFalse(h.monitoring.isListeningTest)
    }

    func testSimulatedImpactUsesTheSamePlayerAndCooldown() async throws {
        let h = try Harness()
        let item = try h.addVoices()[0]
        XCTAssertEqual(h.monitoring.simulateImpact(), .triggered(.played(item.id)))
        XCTAssertEqual(h.monitoring.simulateImpact(), .triggered(.alreadyPlaying))
        h.player.finish()
        XCTAssertEqual(h.monitoring.simulateImpact(), .triggered(.coolingDown))
        XCTAssertEqual(h.player.played, [item.id])
        XCTAssertEqual(h.settings.settings.detectionCount, 0, "Tests are not counted as detections")
    }

    func testResetStatistics() async throws {
        let h = try running()
        h.hit()
        h.monitoring.resetStatistics()
        XCTAssertEqual(h.settings.settings.detectionCount, 0)
        XCTAssertNil(h.settings.settings.lastDetection)
    }
}

@MainActor
final class TaskSchedulerTests: XCTestCase {
    func testRunsOnceAndCanBeCancelled() async throws {
        let scheduler = TaskScheduler()
        let ran = expectation(description: "ran")
        var cancelledRan = false
        let cancelled = scheduler.schedule(after: 0.01) { cancelledRan = true }
        cancelled.cancel()
        _ = scheduler.schedule(after: 0.05) { ran.fulfill() }
        await fulfillment(of: [ran], timeout: 2)
        XCTAssertFalse(cancelledRan)
    }
}
