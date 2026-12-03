import Foundation

public struct CalibrationRecommendation: Equatable, Sendable {
    public let sensitivity: Double
    /// Nil for the motion sensor, which only uses sensitivity.
    public let thresholdDB: Double?
    public let samplesUsed: Int
}

/// Collects a few deliberate hits and proposes a threshold and sensitivity
/// that would have accepted them with a safety margin.
public struct CalibrationSession: Equatable, Sendable {
    public static let requiredSamples = 5
    static let marginDB = 4.0

    public private(set) var samples: [ImpactCandidate] = []

    public init() {}

    public var isComplete: Bool { samples.count >= Self.requiredSamples }

    /// Detector settings used while collecting: permissive, so that soft hits are seen.
    public static func collectionSettings(from base: DetectionSettings) -> DetectionSettings {
        var s = base
        s.sensitivity = 1
        s.thresholdDB = DetectionSettings.thresholdRange.lowerBound
        s.falseTriggerReduction = false
        return s.clamped()
    }

    /// Returns true if the hit was recorded.
    @discardableResult
    public mutating func add(_ candidate: ImpactCandidate) -> Bool {
        guard candidate.accepted, !isComplete else { return false }
        samples.append(candidate)
        return true
    }

    public func recommendation() -> CalibrationRecommendation? {
        guard isComplete else { return nil }
        // Drop the single weakest hit so one accidental tap does not decide the result.
        let forces = samples.compactMap(\.peakG).sorted().dropFirst()
        if let weakest = forces.first {
            return CalibrationRecommendation(
                sensitivity: MotionTapDetector.sensitivity(forThreshold: weakest * 0.7),
                thresholdDB: nil, samplesUsed: samples.count)
        }
        let peaks = samples.map(\.peakDB).sorted().dropFirst()
        let rises = samples.map(\.riseDB).sorted().dropFirst()
        guard let weakestPeak = peaks.first, let weakestRise = rises.first else { return nil }
        let threshold = DetectionSettings.clamp(
            weakestPeak - Self.marginDB, to: DetectionSettings.thresholdRange, fallback: -20)
        let sensitivity = DetectionSettings.clamp(
            (36 - (weakestRise - Self.marginDB)) / 26, to: DetectionSettings.sensitivityRange, fallback: 0.5)
        return CalibrationRecommendation(
            sensitivity: sensitivity, thresholdDB: threshold, samplesUsed: samples.count)
    }
}
