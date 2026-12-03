import Foundation

/// Streaming tap detector for accelerometer samples measured in g.
///
/// Gravity and slow tilting are removed with a ~60 ms high-pass filter. A jolt
/// above the threshold opens an 80 ms window to find its strength. With
/// false-trigger reduction, the Mac must also have been still just before the
/// jolt and must settle again quickly, which rejects lifting and carrying.
public struct MotionTapDetector: Sendable {
    static let baselineTimeConstant = 0.06
    static let settleTime = 0.25
    static let peakWindow = 0.08
    static let decisionWindow = 0.22
    static let tailStart = 0.14
    static let quietBefore = 0.15
    static let refractory = 0.15
    /// Longest rise from first movement to the threshold that still counts as sudden.
    static let leadingEdge = 0.03

    public var settings: DetectionSettings

    private var baseline: (x: Double, y: Double, z: Double)?
    private var lastTime = 0.0
    private var startTime = 0.0
    private var lastBusyTime = -1000.0
    private var burstStart = -1000.0
    private var blockedUntil = 0.0
    private var window: Window?

    private struct Window {
        let onset: Double
        let wasStill: Bool
        var peak: Double
        var tail = 0.0
    }

    public init(settings: DetectionSettings = .default) {
        self.settings = settings.clamped()
    }

    /// Movement needed to count as a tap. 0% = 0.25 g, 50% = 0.071 g, 100% = 0.02 g.
    public static func threshold(sensitivity: Double) -> Double {
        0.25 * pow(0.02 / 0.25, min(max(sensitivity, 0), 1))
    }

    public static func sensitivity(forThreshold g: Double) -> Double {
        let value = log(max(g, 0.000_1) / 0.25) / log(0.02 / 0.25)
        return min(max(value, 0), 1)
    }

    /// Feeds one sample; returns a candidate when a jolt has been judged.
    /// `time` is in seconds and must not go backwards.
    public mutating func process(x: Double, y: Double, z: Double, time: Double) -> ImpactCandidate? {
        guard x.isFinite, y.isFinite, z.isFinite, time.isFinite else { return nil }
        guard var base = baseline else {
            baseline = (x, y, z)
            startTime = time
            lastTime = time
            return nil
        }
        // Samples can arrive in bursts, so never assume less than a nominal step.
        let step = min(max(time - lastTime, 0.001_25), 0.05)
        lastTime = time
        let dx = x - base.x, dy = y - base.y, dz = z - base.z
        let alpha = 1 - exp(-step / Self.baselineTimeConstant)
        base.x += dx * alpha
        base.y += dy * alpha
        base.z += dz * alpha
        baseline = base
        let force = (dx * dx + dy * dy + dz * dz).squareRoot()
        guard time - startTime >= Self.settleTime else { return nil }

        let threshold = Self.threshold(sensitivity: settings.sensitivity)

        if var current = window {
            let age = time - current.onset
            if age <= Self.peakWindow { current.peak = max(current.peak, force) }
            if age >= Self.tailStart { current.tail = max(current.tail, force) }
            if age < Self.decisionWindow {
                window = current
                return nil
            }
            window = nil
            blockedUntil = time + Self.refractory
            lastBusyTime = time
            return judge(current)
        }

        // Movement above half the threshold means the Mac is not at rest.
        if force >= threshold * 0.5 {
            if time - lastBusyTime >= Self.quietBefore { burstStart = time }
            lastBusyTime = time
        }
        if force >= threshold, time >= blockedUntil {
            // Sudden: the threshold was reached right after a still period.
            let wasStill = time - burstStart <= Self.leadingEdge
            window = Window(onset: time, wasStill: wasStill, peak: force)
        }
        return nil
    }

    private func judge(_ w: Window) -> ImpactCandidate {
        let sustained = !w.wasStill || w.tail > w.peak * 0.5
        let rejection: RejectionReason? =
            settings.falseTriggerReduction && sustained ? .sustainedMotion : nil
        return ImpactCandidate(
            onsetTime: w.onset, peakDB: 0, riseDB: 0, decayDB: 0, lowBandRatio: 0,
            rejection: rejection, peakG: w.peak)
    }
}

/// Synthetic accelerometer data used by "Test Trigger" and by the tests.
public enum SyntheticMotion {
    public struct Sample: Sendable {
        public let x, y, z, time: Double
    }

    /// A Mac at rest, then one sharp, quickly fading jolt.
    public static func tap(strength: Double = 0.3, rate: Double = 800) -> [Sample] {
        (0..<Int(rate)).map { index in
            let time = Double(index) / rate
            let age = time - 0.5
            let jolt = age >= 0 ? strength * exp(-age / 0.012) * cos(2 * Double.pi * 90 * age) : 0
            return Sample(x: 0, y: 0, z: -1 + jolt, time: time)
        }
    }
}
