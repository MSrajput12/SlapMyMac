import Foundation

public enum RejectionReason: String, Codable, Sendable, Equatable {
    case belowThreshold
    case notAboveNoiseFloor
    case sustainedSound
    case tooMuchHighFrequency
    case userInput
    case sustainedMotion

    public var description: String {
        switch self {
        case .belowThreshold: return "Peak was below the trigger threshold"
        case .notAboveNoiseFloor: return "Not loud enough compared with the room (raise sensitivity)"
        case .sustainedSound: return "Sound did not die away quickly (speech, music or noise)"
        case .tooMuchHighFrequency: return "Sounded like a click or clap rather than a thud"
        case .userInput: return "Coincided with typing or clicking"
        case .sustainedMotion: return "The Mac kept moving (lifting or carrying, not a tap)"
        }
    }
}

/// Measurements of one sharp sound, and the verdict.
public struct ImpactCandidate: Equatable, Sendable {
    /// Seconds of audio processed before the onset.
    public let onsetTime: Double
    public let peakDB: Double
    public let riseDB: Double
    public let decayDB: Double
    public let lowBandRatio: Double
    public let rejection: RejectionReason?

    /// Strength of a motion sensor hit in g; nil for microphone hits.
    public let peakG: Double?

    public var accepted: Bool { rejection == nil }

    public init(onsetTime: Double, peakDB: Double, riseDB: Double, decayDB: Double,
                lowBandRatio: Double, rejection: RejectionReason?, peakG: Double? = nil) {
        self.peakG = peakG
        self.onsetTime = onsetTime
        self.peakDB = peakDB
        self.riseDB = riseDB
        self.decayDB = decayDB
        self.lowBandRatio = lowBandRatio
        self.rejection = rejection
    }

    public func rejected(_ reason: RejectionReason) -> ImpactCandidate {
        ImpactCandidate(onsetTime: onsetTime, peakDB: peakDB, riseDB: riseDB, decayDB: decayDB,
                        lowBandRatio: lowBandRatio, rejection: reason, peakG: peakG)
    }
}

/// Streaming transient detector for mono audio.
///
/// Audio is cut into ~5 ms frames. A sharp jump starts a 150 ms analysis window,
/// after which the sound is judged on peak level, rise above the noise floor,
/// decay and low-frequency content. The result is independent of the size of the
/// buffers passed to `process`.
///
/// These are acoustic heuristics. They cannot tell a slap apart from every other
/// thud, such as an object being put down on the same desk.
public struct ImpactDetector: Sendable {
    public static let silenceDB: Double = -120
    static let frameDuration = 0.005
    static let windowDuration = 0.150
    static let refractoryDuration = 0.100
    static let minimumAttackDB: Double = 8
    static let candidateFloorDB: Double = -50
    static let lowBandCutoff = 1000.0

    public var settings: DetectionSettings
    public let sampleRate: Double
    /// Estimated ambient level in dBFS.
    public private(set) var noiseFloorDB: Double = -60

    private let frameLength: Int
    private let lowPassCoefficient: Double

    private var frameCount = 0
    private var framePeak: Double = 0
    private var frameEnergy: Double = 0
    private var frameLowEnergy: Double = 0
    private var lowPassState: Double = 0

    private var framesProcessed = 0
    private var previousFrameDB = ImpactDetector.silenceDB
    private var refractoryFrames = 0
    private var window: Window?

    private struct Window {
        let onsetFrame: Int
        let floorAtOnset: Double
        var peak: Double = 0
        var frameDB: [Double] = []
        var energy: Double = 0
        var lowEnergy: Double = 0
    }

    public init(sampleRate: Double, settings: DetectionSettings = .default) {
        let rate = sampleRate.isFinite && sampleRate >= 8000 ? sampleRate : 44100
        self.sampleRate = rate
        self.settings = settings.clamped()
        frameLength = max(1, Int((rate * Self.frameDuration).rounded()))
        lowPassCoefficient = 1 - exp(-2 * Double.pi * Self.lowBandCutoff / rate)
    }

    public static func decibels(_ amplitude: Double) -> Double {
        amplitude > 0.000_001 ? 20 * log10(amplitude) : silenceDB
    }

    public mutating func process(_ samples: [Float]) -> [ImpactCandidate] {
        samples.withUnsafeBufferPointer { process($0) }
    }

    public mutating func process(_ samples: UnsafeBufferPointer<Float>) -> [ImpactCandidate] {
        var results: [ImpactCandidate] = []
        for raw in samples {
            var x = Double(raw)
            if !x.isFinite { x = 0 }
            lowPassState += lowPassCoefficient * (x - lowPassState)
            framePeak = max(framePeak, abs(x))
            frameEnergy += x * x
            frameLowEnergy += lowPassState * lowPassState
            frameCount += 1
            if frameCount == frameLength {
                if let candidate = finishFrame() { results.append(candidate) }
            }
        }
        return results
    }

    private mutating func finishFrame() -> ImpactCandidate? {
        let peak = framePeak
        let energy = frameEnergy
        let lowEnergy = frameLowEnergy
        let rmsDB = Self.decibels((energy / Double(frameLength)).squareRoot())
        frameCount = 0
        framePeak = 0
        frameEnergy = 0
        frameLowEnergy = 0

        let frameIndex = framesProcessed
        framesProcessed += 1
        let previous = previousFrameDB
        previousFrameDB = rmsDB

        if window == nil {
            if refractoryFrames > 0 {
                refractoryFrames -= 1
            } else if frameIndex > 20,
                      Self.decibels(peak) >= Self.candidateFloorDB,
                      rmsDB - previous >= Self.minimumAttackDB,
                      rmsDB - noiseFloorDB >= 6 {
                window = Window(onsetFrame: frameIndex, floorAtOnset: noiseFloorDB)
            }
        }

        guard var current = window else {
            // Fall quickly towards quieter rooms, rise slowly into louder ones.
            let rate = rmsDB < noiseFloorDB ? 0.08 : 0.01
            noiseFloorDB += (max(rmsDB, -90) - noiseFloorDB) * rate
            return nil
        }

        current.peak = max(current.peak, peak)
        // The first 30 ms describe the character of the hit.
        if current.frameDB.count < 6 {
            current.energy += energy
            current.lowEnergy += lowEnergy
        }
        current.frameDB.append(rmsDB)

        let windowFrames = Int((Self.windowDuration / Self.frameDuration).rounded())
        if current.frameDB.count < windowFrames {
            window = current
            return nil
        }

        window = nil
        refractoryFrames = Int((Self.refractoryDuration / Self.frameDuration).rounded())
        return evaluate(current)
    }

    private mutating func evaluate(_ w: Window) -> ImpactCandidate {
        let peakDB = Self.decibels(w.peak)
        let loudest = w.frameDB.max() ?? Self.silenceDB
        let tail = w.frameDB.suffix(8)
        // Average the tail in the power domain.
        let tailPower = tail.reduce(0.0) { $0 + pow(10, $1 / 10) } / Double(max(tail.count, 1))
        let tailDB = tailPower > 0 ? 10 * log10(tailPower) : Self.silenceDB
        let decay = loudest - tailDB
        let rise = loudest - w.floorAtOnset
        let lowRatio = w.energy > 0 ? min(1, w.lowEnergy / w.energy) : 0

        let rejection: RejectionReason?
        if peakDB < settings.thresholdDB {
            rejection = .belowThreshold
        } else if rise < settings.requiredRiseDB {
            rejection = .notAboveNoiseFloor
        } else if settings.falseTriggerReduction && decay < settings.mode.requiredDecayDB {
            rejection = .sustainedSound
        } else if settings.falseTriggerReduction && lowRatio < settings.mode.minimumLowBandRatio {
            rejection = .tooMuchHighFrequency
        } else {
            rejection = nil
        }

        // A sound that never died away is the new background level.
        if decay < 6 { noiseFloorDB = max(noiseFloorDB, tailDB) }

        return ImpactCandidate(
            onsetTime: Double(w.onsetFrame) * Self.frameDuration,
            peakDB: peakDB, riseDB: rise, decayDB: decay,
            lowBandRatio: lowRatio, rejection: rejection
        )
    }
}

/// Synthetic audio used by "Simulate impact" and by the automated tests.
public enum SyntheticAudio {
    /// A quiet lead-in followed by a short, low-pitched, quickly decaying thud.
    public static func impact(sampleRate: Double, amplitude: Double = 0.8,
                              frequency: Double = 180, leadIn: Double = 0.3) -> [Float] {
        var out = silence(sampleRate: sampleRate, duration: leadIn)
        let count = Int(sampleRate * 0.4)
        out.reserveCapacity(out.count + count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let envelope = exp(-t / 0.018)
            out.append(Float(amplitude * envelope * cos(2 * Double.pi * frequency * t)))
        }
        return out
    }

    /// Deterministic low-level noise.
    public static func silence(sampleRate: Double, duration: Double, amplitude: Double = 0.0005) -> [Float] {
        var state: UInt64 = 0x2545_F491_4F6C_DD1D
        return (0..<max(0, Int(sampleRate * duration))).map { _ in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            let unit = Double(state % 20001) / 10000 - 1
            return Float(unit * amplitude)
        }
    }
}
