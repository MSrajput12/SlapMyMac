import Foundation

/// Presents the motion sensor and the microphone as one source, using whichever
/// method is selected. Only one of the two can ever be running.
@MainActor
public final class RoutedDetectionSource: DetectionSource {
    private let sensor: DetectionSource
    private let microphone: DetectionSource
    private let method: () -> DetectionMethod
    private var active: DetectionSource?

    public var onCandidate: ((ImpactCandidate) -> Void)?
    public var onInterrupted: (() -> Void)?

    public init(sensor: DetectionSource, microphone: DetectionSource,
                method: @escaping () -> DetectionMethod) {
        self.sensor = sensor
        self.microphone = microphone
        self.method = method
        for source in [sensor, microphone] {
            source.onCandidate = { [weak self, weak source] candidate in
                guard let self, let source, source === self.active else { return }
                self.onCandidate?(candidate)
            }
            source.onInterrupted = { [weak self, weak source] in
                guard let self, let source, source === self.active else { return }
                self.onInterrupted?()
            }
        }
    }

    public var isRunning: Bool { active?.isRunning ?? false }
    public var lastDataTime: TimeInterval? { active?.lastDataTime }

    public func start(settings: DetectionSettings) throws {
        stop()
        let next = method() == .sensor ? sensor : microphone
        try next.start(settings: settings)
        active = next
    }

    public func update(settings: DetectionSettings) {
        active?.update(settings: settings)
    }

    public func stop() {
        active?.stop()
        active = nil
    }
}

/// The motion sensor needs no microphone permission.
@MainActor
public final class MethodPermission: MicrophonePermissionProviding {
    private let microphone: MicrophonePermissionProviding
    private let method: () -> DetectionMethod

    public init(microphone: MicrophonePermissionProviding, method: @escaping () -> DetectionMethod) {
        self.microphone = microphone
        self.method = method
    }

    public var status: MicrophonePermission {
        method() == .sensor ? .granted : microphone.status
    }

    public func request(_ completion: @escaping @MainActor () -> Void) {
        microphone.request(completion)
    }
}
