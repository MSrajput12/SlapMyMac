import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

final class ImpactDetectorTests: XCTestCase {
    private let rate = 48000.0

    private func run(_ audio: [Float], settings: DetectionSettings = .default,
                     chunk: Int = 4096, sampleRate: Double? = nil) -> [ImpactCandidate] {
        var detector = ImpactDetector(sampleRate: sampleRate ?? rate, settings: settings)
        var found: [ImpactCandidate] = []
        var index = 0
        while index < audio.count {
            let end = min(index + chunk, audio.count)
            found += detector.process(Array(audio[index..<end]))
            index = end
        }
        return found
    }

    private func tone(amplitude: Double, frequency: Double, duration: Double) -> [Float] {
        (0..<Int(rate * duration)).map {
            Float(amplitude * sin(2 * Double.pi * frequency * Double($0) / rate))
        }
    }

    func testThudIsAcceptedExactlyOnce() {
        let found = run(SyntheticAudio.impact(sampleRate: rate))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.accepted, true)
        XCTAssertEqual(found.first?.onsetTime ?? 0, 0.3, accuracy: 0.01)
    }

    func testThudIsAcceptedInEveryModeAndAtCommonSampleRates() {
        for mode in DetectionMode.allCases {
            for sampleRate in [16000.0, 44100, 48000, 96000] {
                var settings = DetectionSettings.default
                settings.mode = mode
                let found = run(SyntheticAudio.impact(sampleRate: sampleRate),
                                settings: settings, sampleRate: sampleRate)
                XCTAssertEqual(found.filter(\.accepted).count, 1, "\(mode) at \(sampleRate)")
            }
        }
    }

    func testResultDoesNotDependOnBufferSize() {
        let audio = SyntheticAudio.impact(sampleRate: rate)
        let reference = run(audio, chunk: audio.count)
        for chunk in [1, 97, 240, 1024, 4800] {
            XCTAssertEqual(run(audio, chunk: chunk), reference, "chunk \(chunk)")
        }
    }

    func testQuietRoomProducesNothing() {
        XCTAssertTrue(run(SyntheticAudio.silence(sampleRate: rate, duration: 3)).isEmpty)
    }

    func testSustainedToneIsRejected() {
        let audio = SyntheticAudio.silence(sampleRate: rate, duration: 0.4)
            + tone(amplitude: 0.6, frequency: 220, duration: 1)
        let found = run(audio)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.rejection, .sustainedSound)
    }

    func testGradualFadeInIsIgnored() {
        let swell = (0..<Int(rate * 2)).map { i -> Float in
            let t = Double(i) / rate
            return Float(0.5 * (t / 2) * sin(2 * Double.pi * 300 * t))
        }
        let audio = SyntheticAudio.silence(sampleRate: rate, duration: 0.4) + swell
        XCTAssertTrue(run(audio).filter(\.accepted).isEmpty)
    }

    func testSoftHitIsBelowThreshold() {
        let found = run(SyntheticAudio.impact(sampleRate: rate, amplitude: 0.03))
        XCTAssertEqual(found.first?.rejection, .belowThreshold)
    }

    func testLowSensitivityRejectsHitThatBarelyBeatsTheRoom() {
        var settings = DetectionSettings.default
        settings.sensitivity = 0
        settings.thresholdDB = -40
        let noisy = SyntheticAudio.silence(sampleRate: rate, duration: 2, amplitude: 0.02)
        let hit = SyntheticAudio.impact(sampleRate: rate, amplitude: 0.2, leadIn: 0)
        let mixed = noisy + zip(hit, SyntheticAudio.silence(
            sampleRate: rate, duration: 0.4, amplitude: 0.02)).map { $0 + $1 }
        XCTAssertEqual(run(mixed, settings: settings).first?.rejection, .notAboveNoiseFloor)
        settings.sensitivity = 1
        XCTAssertEqual(run(mixed, settings: settings).first?.accepted, true)
    }

    func testHighPitchedClickIsRejectedUnlessReductionIsOff() {
        let click = SyntheticAudio.impact(sampleRate: rate, frequency: 9000)
        var settings = DetectionSettings.default
        XCTAssertEqual(run(click, settings: settings).first?.rejection, .tooMuchHighFrequency)
        settings.falseTriggerReduction = false
        XCTAssertEqual(run(click, settings: settings).first?.accepted, true)
    }

    func testSeparateHitsAreEachReported() {
        let one = SyntheticAudio.impact(sampleRate: rate, leadIn: 0.5)
        XCTAssertEqual(run(one + one + one).filter(\.accepted).count, 3)
    }

    func testInvalidSamplesDoNotCorruptState() {
        let audio = [Float.nan, .infinity, -.infinity] + SyntheticAudio.impact(sampleRate: rate)
        let found = run(audio)
        XCTAssertEqual(found.filter(\.accepted).count, 1)
        XCTAssertTrue(found.allSatisfy { $0.peakDB.isFinite && $0.riseDB.isFinite })
    }

    func testSettingsAreClampedAndDecodeTolerantly() throws {
        let wild = DetectionSettings(sensitivity: 9, thresholdDB: 20, cooldown: -.infinity).clamped()
        XCTAssertEqual(wild.sensitivity, 1)
        XCTAssertEqual(wild.thresholdDB, -3)
        XCTAssertEqual(wild.cooldown, 1.5)
        let json = Data(#"{"sensitivity": 0.8, "mode": "unknown"}"#.utf8)
        let decoded = try JSONDecoder().decode(DetectionSettings.self, from: json)
        XCTAssertEqual(decoded.sensitivity, 0.8)
        XCTAssertEqual(decoded.mode, .balanced)
        XCTAssertEqual(decoded.cooldown, 1.5)
    }

    func testHigherSensitivityNeedsSmallerRise() {
        var low = DetectionSettings.default, high = DetectionSettings.default
        low.sensitivity = 0.1
        high.sensitivity = 0.9
        XCTAssertGreaterThan(low.requiredRiseDB, high.requiredRiseDB)
    }

    func testCalibrationRecommendsSettingsThatAcceptTheCollectedHits() {
        var session = CalibrationSession()
        XCTAssertNil(session.recommendation())
        XCTAssertFalse(session.add(candidate(rejection: .belowThreshold)))
        for peak in [-30.0, -14, -12, -10, -9] {
            XCTAssertTrue(session.add(candidate(peak: peak, rise: peak + 50)))
        }
        XCTAssertTrue(session.isComplete)
        XCTAssertFalse(session.add(candidate()))
        let result = session.recommendation()
        // The single weakest hit (-30) is ignored.
        XCTAssertEqual(result?.thresholdDB, -18)
        var settings = DetectionSettings.default
        settings.sensitivity = result?.sensitivity ?? 0
        XCTAssertLessThanOrEqual(settings.requiredRiseDB, 36)
    }

    func testWaveformBuilderIsChunkIndependentAndNormalised() {
        let samples: [Float] = (0..<1000).map { Float($0 % 100) / 200 }
        var whole = WaveformBuilder(totalFrames: samples.count, bins: 10)
        whole.append(samples)
        var pieces = WaveformBuilder(totalFrames: samples.count, bins: 10)
        pieces.append(Array(samples[0..<333]))
        pieces.append(Array(samples[333...]))
        XCTAssertEqual(whole.normalized(), pieces.normalized())
        XCTAssertEqual(whole.normalized().count, 10)
        XCTAssertEqual(whole.normalized().max(), 1)
    }
}
