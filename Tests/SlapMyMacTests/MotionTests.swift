import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

final class MotionTapDetectorTests: XCTestCase {
    private func run(_ samples: [SyntheticMotion.Sample],
                     settings: DetectionSettings = .default) -> [ImpactCandidate] {
        var detector = MotionTapDetector(settings: settings)
        return samples.compactMap { detector.process(x: $0.x, y: $0.y, z: $0.z, time: $0.time) }
    }

    func testTapsOfMeasuredStrengthPassAtDefaultSensitivity() {
        // Range reported by the sensor test on a MacBook Air.
        for strength in [0.105, 0.125, 0.158] {
            let found = run(SyntheticMotion.tap(strength: strength))
            XCTAssertEqual(found.filter(\.accepted).count, 1, "\(strength)")
            XCTAssertEqual(found.first?.peakG ?? 0, strength, accuracy: strength * 0.15)
        }
    }

    func testTapWithAGradualLeadingEdgeIsAccepted() {
        // Rises over 12 ms, passing half the threshold before reaching it.
        let samples = (0..<800).map { i -> SyntheticMotion.Sample in
            let age = Double(i) / 800 - 0.5
            var jolt = 0.0
            if age >= -0.012, age < 0 { jolt = 0.13 * (1 + age / 0.012) }
            if age >= 0 { jolt = 0.13 * exp(-age / 0.015) }
            return .init(x: 0, y: 0, z: -1 + jolt, time: Double(i) / 800)
        }
        let found = run(samples)
        XCTAssertEqual(found.count, 1)
        XCTAssertNil(found.first?.rejection)
    }

    func testGraduallyBuildingMovementIsRejected() {
        // A wobble that grows over a quarter of a second, like picking the Mac up.
        let samples = (0..<1600).map { i -> SyntheticMotion.Sample in
            let t = Double(i) / 800
            let growth = min(max((t - 0.5) / 0.25, 0), 1)
            return .init(x: 0.2 * growth * sin(2 * Double.pi * 25 * t), y: 0, z: -1, time: t)
        }
        let found = run(samples)
        XCTAssertFalse(found.isEmpty)
        XCTAssertTrue(found.allSatisfy { $0.rejection == .sustainedMotion })
    }

    func testRestingNoiseProducesNothing() {
        let samples = (0..<4000).map { i in
            SyntheticMotion.Sample(x: i % 2 == 0 ? 0.0028 : -0.0028, y: 0, z: -1, time: Double(i) / 800)
        }
        XCTAssertTrue(run(samples).isEmpty)
    }

    func testSlowTiltIsIgnored() {
        let samples = (0..<2400).map { i -> SyntheticMotion.Sample in
            let t = Double(i) / 800
            let angle = t / 3 * 0.5
            return .init(x: sin(angle), y: 0, z: -cos(angle), time: t)
        }
        XCTAssertTrue(run(samples).isEmpty)
    }

    func testShakingIsRejected() {
        let samples = (0..<2400).map { i -> SyntheticMotion.Sample in
            let t = Double(i) / 800
            let shake = t > 0.5 ? 0.3 * sin(2 * Double.pi * 20 * t) : 0
            return .init(x: shake, y: 0, z: -1, time: t)
        }
        let found = run(samples)
        XCTAssertFalse(found.isEmpty)
        XCTAssertTrue(found.allSatisfy { $0.rejection == .sustainedMotion })
    }

    func testLowSensitivityIgnoresGentleTap() {
        var settings = DetectionSettings.default
        settings.sensitivity = 0.1
        XCTAssertTrue(run(SyntheticMotion.tap(strength: 0.12), settings: settings).isEmpty)
        settings.sensitivity = 0.5
        XCTAssertEqual(run(SyntheticMotion.tap(strength: 0.12), settings: settings).count, 1)
    }

    func testThresholdMappingRoundTrips() {
        XCTAssertEqual(MotionTapDetector.threshold(sensitivity: 0), 0.25, accuracy: 1e-9)
        XCTAssertEqual(MotionTapDetector.threshold(sensitivity: 1), 0.02, accuracy: 1e-9)
        let g = MotionTapDetector.threshold(sensitivity: 0.37)
        XCTAssertEqual(MotionTapDetector.sensitivity(forThreshold: g), 0.37, accuracy: 1e-9)
    }

    func testBurstDeliveryStillDetects() {
        // Four samples share each arrival time.
        let bursty = SyntheticMotion.tap(strength: 0.15).enumerated().map { i, s in
            SyntheticMotion.Sample(x: s.x, y: s.y, z: s.z, time: Double(i / 4) * 4 / 800)
        }
        XCTAssertEqual(run(bursty).filter(\.accepted).count, 1)
    }

    func testSensorCalibration() {
        var session = CalibrationSession()
        for g in [0.158, 0.145, 0.125, 0.145, 0.05] {
            session.add(ImpactCandidate(onsetTime: 0, peakDB: 0, riseDB: 0, decayDB: 0,
                                        lowBandRatio: 0, rejection: nil, peakG: g))
        }
        let result = session.recommendation()
        XCTAssertNil(result?.thresholdDB)
        // The weakest hit is dropped; the threshold sits below the next one.
        XCTAssertEqual(MotionTapDetector.threshold(sensitivity: result?.sensitivity ?? 0),
                       0.125 * 0.7, accuracy: 1e-6)
    }
}

@MainActor
final class MethodRoutingTests: XCTestCase {
    func testOnlyTheSelectedSourceRunsAndIsHeard() async throws {
        let sensor = FakeSource(), microphone = FakeSource()
        var method = DetectionMethod.sensor
        let routed = RoutedDetectionSource(sensor: sensor, microphone: microphone, method: { method })
        var heard = 0
        routed.onCandidate = { _ in heard += 1 }
        try routed.start(settings: .default)
        XCTAssertTrue(sensor.isRunning)
        XCTAssertFalse(microphone.isRunning)
        microphone.onCandidate?(candidate())
        sensor.onCandidate?(candidate())
        XCTAssertEqual(heard, 1)
        method = .microphone
        try routed.start(settings: .default)
        XCTAssertFalse(sensor.isRunning)
        XCTAssertTrue(microphone.isRunning)
        routed.stop()
        XCTAssertFalse(routed.isRunning)
    }

    func testSensorNeedsNoMicrophonePermission() async {
        let microphone = FakePermission()
        microphone.status = .denied
        var method = DetectionMethod.sensor
        let permission = MethodPermission(microphone: microphone, method: { method })
        XCTAssertEqual(permission.status, .granted)
        method = .microphone
        XCTAssertEqual(permission.status, .denied)
    }

    func testChangingMethodRestartsOnce() async throws {
        let h = try Harness()
        h.monitoring.start()
        h.monitoring.setMethod(.sensor)
        XCTAssertEqual(h.source.startCount, 2)
        XCTAssertEqual(h.source.startsWhileRunning, 0)
        h.monitoring.setMethod(.sensor)
        XCTAssertEqual(h.source.startCount, 2)
    }

    func testSensorTestTriggerPlays() async throws {
        let h = try Harness()
        let item = try h.addVoices()[0]
        h.monitoring.setMethod(.sensor)
        XCTAssertEqual(h.monitoring.simulateImpact(), .triggered(.played(item.id)))
    }

    func testSavedOptInSurvivesTheNewSettingsFormat() async {
        let storage = MemoryStorage()
        storage.setData(Data(#"{"microphoneDetectionEnabled":true}"#.utf8),
                        forKey: SettingsManager.storageKey)
        let settings = SettingsManager(storage: storage).settings
        XCTAssertTrue(settings.detectionEnabled)
        XCTAssertEqual(settings.method, .sensor)
    }
}
