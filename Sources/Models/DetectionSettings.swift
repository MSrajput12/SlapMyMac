import Foundation

/// How aggressively non-impact sounds are rejected.
public enum DetectionMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case strict, balanced, responsive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strict: return "Strict"
        case .balanced: return "Balanced"
        case .responsive: return "Responsive"
        }
    }

    public var explanation: String {
        switch self {
        case .strict: return "Fewest false triggers. Needs a firm, dull thud on the body."
        case .balanced: return "Recommended starting point."
        case .responsive: return "Reacts to lighter hits, and to more unrelated noises."
        }
    }

    /// How far (dB) the end of the analysis window must fall below the peak.
    public var requiredDecayDB: Double {
        switch self {
        case .strict: return 16
        case .balanced: return 12
        case .responsive: return 8
        }
    }

    /// Minimum share of onset energy below roughly 1 kHz (0 disables the check).
    public var minimumLowBandRatio: Double {
        switch self {
        case .strict: return 0.30
        case .balanced: return 0.12
        case .responsive: return 0
        }
    }
}

public struct DetectionSettings: Codable, Equatable, Sendable {
    public static let sensitivityRange: ClosedRange<Double> = 0...1
    public static let thresholdRange: ClosedRange<Double> = -45 ... -3
    public static let cooldownRange: ClosedRange<Double> = 0.3...10

    /// 0 = needs a hit far louder than the room, 1 = a hit slightly louder than the room.
    public var sensitivity: Double
    /// Absolute minimum peak level of an impact, in dBFS.
    public var thresholdDB: Double
    /// Minimum seconds between two triggered playbacks.
    public var cooldown: Double
    public var mode: DetectionMode
    /// Enables the decay and low-frequency checks.
    public var falseTriggerReduction: Bool
    /// Ignores impacts that coincide with a key press or mouse/trackpad click.
    public var ignoreWhileTyping: Bool

    public init(
        sensitivity: Double = 0.5,
        thresholdDB: Double = -20,
        cooldown: Double = 1.5,
        mode: DetectionMode = .balanced,
        falseTriggerReduction: Bool = true,
        ignoreWhileTyping: Bool = true
    ) {
        self.sensitivity = sensitivity
        self.thresholdDB = thresholdDB
        self.cooldown = cooldown
        self.mode = mode
        self.falseTriggerReduction = falseTriggerReduction
        self.ignoreWhileTyping = ignoreWhileTyping
    }

    public static let `default` = DetectionSettings()

    /// Required rise above the ambient noise floor, in dB.
    public var requiredRiseDB: Double {
        36 - 26 * clamped().sensitivity
    }

    public func clamped() -> DetectionSettings {
        var copy = self
        copy.sensitivity = Self.clamp(sensitivity, to: Self.sensitivityRange, fallback: 0.5)
        copy.thresholdDB = Self.clamp(thresholdDB, to: Self.thresholdRange, fallback: -20)
        copy.cooldown = Self.clamp(cooldown, to: Self.cooldownRange, fallback: 1.5)
        return copy
    }

    static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case sensitivity, thresholdDB, cooldown, mode, falseTriggerReduction, ignoreWhileTyping
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DetectionSettings()
        sensitivity = (try? c.decode(Double.self, forKey: .sensitivity)) ?? d.sensitivity
        thresholdDB = (try? c.decode(Double.self, forKey: .thresholdDB)) ?? d.thresholdDB
        cooldown = (try? c.decode(Double.self, forKey: .cooldown)) ?? d.cooldown
        mode = (try? c.decode(DetectionMode.self, forKey: .mode)) ?? d.mode
        falseTriggerReduction = (try? c.decode(Bool.self, forKey: .falseTriggerReduction)) ?? d.falseTriggerReduction
        ignoreWhileTyping = (try? c.decode(Bool.self, forKey: .ignoreWhileTyping)) ?? d.ignoreWhileTyping
        self = clamped()
    }
}
