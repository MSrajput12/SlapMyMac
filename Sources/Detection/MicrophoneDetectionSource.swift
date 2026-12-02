import AVFoundation

enum DetectionError: Error {
    case noInputDevice
}

/// What the audio thread hands back to the main actor: numbers only, never audio.
struct AudioAnalysis: Sendable {
    let candidates: [ImpactCandidate]
    let peakDB: Double
    let noiseFloorDB: Double
}

/// Runs the detector on the audio thread. Samples are analysed in memory and
/// discarded; nothing is recorded, stored or transmitted.
private final class AudioProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var detector: ImpactDetector?
    private var settings: DetectionSettings

    init(settings: DetectionSettings) {
        self.settings = settings
    }

    func update(settings: DetectionSettings) {
        lock.lock()
        defer { lock.unlock() }
        self.settings = settings
        detector?.settings = settings
    }

    func process(_ buffer: AVAudioPCMBuffer) -> AudioAnalysis? {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return nil }
        let count = Int(buffer.frameLength)
        let stride = buffer.stride
        var mono = [Float](repeating: 0, count: count)
        var peak: Float = 0
        for i in 0..<count {
            let value = channels[0][i * stride]
            mono[i] = value
            peak = max(peak, abs(value))
        }

        lock.lock()
        defer { lock.unlock() }
        let rate = buffer.format.sampleRate
        if detector == nil || detector?.sampleRate != rate {
            detector = ImpactDetector(sampleRate: rate, settings: settings)
        }
        let candidates = detector?.process(mono) ?? []
        return AudioAnalysis(
            candidates: candidates,
            peakDB: ImpactDetector.decibels(Double(peak)),
            noiseFloorDB: detector?.noiseFloorDB ?? ImpactDetector.silenceDB)
    }
}

/// Microphone impact detection using the system's default input device.
@MainActor
final class MicrophoneDetectionSource: DetectionSource {
    var onCandidate: ((ImpactCandidate) -> Void)?
    var onInterrupted: (() -> Void)?
    var onLevel: ((_ peakDB: Double, _ noiseFloorDB: Double) -> Void)?

    private(set) var lastDataTime: TimeInterval?
    private var engine: AVAudioEngine?
    private var processor: AudioProcessor?
    private var configurationObserver: NSObjectProtocol?
    private var generation = 0
    private let clock: () -> TimeInterval

    init(clock: @escaping () -> TimeInterval) {
        self.clock = clock
    }

    var isRunning: Bool { engine != nil }

    func start(settings: DetectionSettings) throws {
        stop()
        guard AVCaptureDevice.default(for: .audio) != nil else { throw DetectionError.noInputDevice }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw DetectionError.noInputDevice }

        let processor = AudioProcessor(settings: settings)
        generation += 1
        let current = generation
        Self.installTap(on: input, processor: processor) { [weak self] analysis in
            Task { @MainActor [weak self] in self?.deliver(analysis, generation: current) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }

        self.engine = engine
        self.processor = processor
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.configurationChanged(generation: current) }
        }
    }

    func update(settings: DetectionSettings) {
        processor?.update(settings: settings)
    }

    /// Releases the microphone.
    func stop() {
        generation += 1
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
        configurationObserver = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        processor = nil
        lastDataTime = nil
    }

    /// Created outside the main actor because Core Audio calls it on its own thread.
    private nonisolated static func installTap(
        on node: AVAudioInputNode, processor: AudioProcessor,
        deliver: @escaping @Sendable (AudioAnalysis) -> Void
    ) {
        // A nil format uses the node's current format and avoids mismatch exceptions.
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            if let analysis = processor.process(buffer) { deliver(analysis) }
        }
    }

    private func deliver(_ analysis: AudioAnalysis, generation: Int) {
        // Ignore buffers that were in flight when the engine stopped.
        guard generation == self.generation else { return }
        lastDataTime = clock()
        onLevel?(analysis.peakDB, analysis.noiseFloorDB)
        for candidate in analysis.candidates {
            onCandidate?(candidate)
        }
    }

    private func configurationChanged(generation: Int) {
        guard generation == self.generation, let engine, !engine.isRunning else { return }
        onInterrupted?()
    }
}
