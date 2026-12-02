import Foundation

public enum MicrophonePermission: String, Sendable {
    case notDetermined, granted, denied, restricted
}

@MainActor
public protocol MicrophonePermissionProviding: AnyObject {
    var status: MicrophonePermission { get }
    func request(_ completion: @escaping @MainActor () -> Void)
}

/// A detection method. Implementations deliver events on the main actor.
@MainActor
public protocol DetectionSource: AnyObject {
    var isRunning: Bool { get }
    /// Seconds (same clock as the service) when audio last arrived.
    var lastDataTime: TimeInterval? { get }
    var onCandidate: ((ImpactCandidate) -> Void)? { get set }
    var onInterrupted: (() -> Void)? { get set }
    func start(settings: DetectionSettings) throws
    func update(settings: DetectionSettings)
    func stop()
}

public protocol ScheduledTask: AnyObject {
    func cancel()
}

@MainActor
public protocol Scheduling: AnyObject {
    func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> ScheduledTask
}

@MainActor
public protocol InputActivityProviding: AnyObject {
    /// Seconds since the last key press or mouse/trackpad click.
    func secondsSinceLastInput() -> TimeInterval
}

public enum SuspensionReason: String, Sendable, CaseIterable {
    case systemSleep, waking, displaySleep, inactiveSession

    public var description: String {
        switch self {
        case .systemSleep: return "Mac is sleeping"
        case .waking: return "Recovering after wake"
        case .displaySleep: return "Display is asleep"
        case .inactiveSession: return "Another user session is active"
        }
    }
}

public enum MonitoringStatus: Equatable, Sendable {
    case off
    case paused
    case suspended(SuspensionReason)
    case methodDisabled
    case needsPermission
    case permissionDenied
    case retrying(attempt: Int)
    case active
    case failed

    public var title: String {
        switch self {
        case .off: return "Monitoring Off"
        case .paused: return "Detection Paused"
        case .suspended(let reason): return reason.description
        case .methodDisabled: return "Tap Detection Not Enabled"
        case .needsPermission: return "Waiting for Microphone Permission"
        case .permissionDenied: return "Microphone Access Denied"
        case .retrying(let attempt): return "Reconnecting (attempt \(attempt))"
        case .active: return "Monitoring Active"
        case .failed: return "Detection Failed"
        }
    }

    public var isHealthy: Bool { self == .active }
}

public enum ImpactDisposition: Equatable, Sendable {
    case triggered(TriggerOutcome)
    case rejected(RejectionReason)
    case testOnly
    case calibration
    case ignoredDuringPlayback

    public var description: String {
        switch self {
        case .triggered(let outcome): return outcome.description
        case .rejected(let reason): return reason.description
        case .testOnly: return "Detected (listening test, no playback)"
        case .calibration: return "Recorded for calibration"
        case .ignoredDuringPlayback: return "Ignored while audio was playing"
        }
    }
}

/// Owns the detection source's lifecycle. All state changes funnel into
/// `reconcile()`, which makes starting idempotent: there is never more than one
/// running source or pending retry.
@MainActor
public final class MonitoringService {
    public static let retryDelays: [TimeInterval] = [1, 2, 4, 8, 15]
    public static let wakeDelay: TimeInterval = 2
    public static let stallTimeout: TimeInterval = 4
    public static let inputWindow: TimeInterval = 0.5

    private let source: DetectionSource
    private let permission: MicrophonePermissionProviding
    private let scheduler: Scheduling
    private let input: InputActivityProviding
    private let settings: SettingsManager
    private let coordinator: TriggerCoordinator
    private let diagnostics: DiagnosticsManager
    private let clock: () -> TimeInterval
    private let date: () -> Date

    public private(set) var status: MonitoringStatus = .off
    public private(set) var isPaused = false
    public private(set) var suspensions: Set<SuspensionReason> = []
    /// Listen and report, without playing audio.
    public private(set) var isListeningTest = false
    public private(set) var calibration: CalibrationSession?
    public private(set) var lastCandidate: ImpactCandidate?
    public private(set) var lastDisposition: ImpactDisposition?
    public private(set) var rejectedCount = 0
    public private(set) var lastRecovery: String?
    public private(set) var isShutDown = false
    public var onChange: (() -> Void)?

    private var retryCount = 0
    private var retryTask: ScheduledTask?
    private var wakeTask: ScheduledTask?
    private var startedAt: TimeInterval = 0
    private var awaitingRecovery = false
    private var permissionRequestInFlight = false

    public init(source: DetectionSource, permission: MicrophonePermissionProviding,
                scheduler: Scheduling, input: InputActivityProviding, settings: SettingsManager,
                coordinator: TriggerCoordinator, diagnostics: DiagnosticsManager,
                clock: @escaping () -> TimeInterval, date: @escaping () -> Date = { Date() }) {
        self.source = source
        self.permission = permission
        self.scheduler = scheduler
        self.input = input
        self.settings = settings
        self.coordinator = coordinator
        self.diagnostics = diagnostics
        self.clock = clock
        self.date = date
        source.onCandidate = { [weak self] in self?.handle($0) }
        source.onInterrupted = { [weak self] in self?.handleInterruption() }
    }

    public var isSourceRunning: Bool { source.isRunning }

    private var wantsAudio: Bool {
        (settings.settings.monitoringEnabled && !isPaused) || isListeningTest || calibration != nil
    }

    private var effectiveSettings: DetectionSettings {
        let base = settings.settings.detection
        return calibration == nil ? base : CalibrationSession.collectionSettings(from: base)
    }

    // MARK: - User controls

    /// Call once at launch (or after `shutdown`). Resumes the saved ON/OFF choice,
    /// or starts switched off if automatic start is disabled.
    public func start() {
        isShutDown = false
        if !settings.settings.startMonitoringAutomatically {
            settings.update { $0.monitoringEnabled = false }
        }
        reconcile()
    }

    public func stop() {
        setEnabled(false)
    }

    public func setDetectionEnabled(_ enabled: Bool) {
        resetRetries()
        settings.update { $0.detectionEnabled = enabled }
        if !enabled {
            isListeningTest = false
            calibration = nil
        }
        diagnostics.log("Tap detection \(enabled ? "enabled" : "disabled")", category: "detection")
        reconcile()
    }

    /// Switches between the motion sensor and the microphone.
    public func setMethod(_ method: DetectionMethod) {
        guard settings.settings.method != method else { return }
        resetRetries()
        calibration = nil
        if source.isRunning { source.stop() }
        lastCandidate = nil
        lastDisposition = nil
        settings.update { $0.method = method }
        diagnostics.log("Detection method: \(method.title)", category: "detection")
        reconcile()
    }

    public func setEnabled(_ enabled: Bool) {
        isPaused = false
        resetRetries()
        settings.update { $0.monitoringEnabled = enabled }
        diagnostics.log("Monitoring turned \(enabled ? "on" : "off")", category: "monitoring")
        reconcile()
    }

    public func pause() {
        guard settings.settings.monitoringEnabled, !isPaused else { return }
        isPaused = true
        diagnostics.log("Detection paused", category: "monitoring")
        reconcile()
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        resetRetries()
        diagnostics.log("Detection resumed", category: "monitoring")
        reconcile()
    }

    public func retryNow() {
        resetRetries()
        reconcile()
    }

    public func settingsDidChange() {
        if source.isRunning { source.update(settings: effectiveSettings) }
        reconcile()
    }

    public func setListeningTest(_ on: Bool) {
        guard isListeningTest != on else { return }
        isListeningTest = on
        resetRetries()
        if source.isRunning { source.update(settings: effectiveSettings) }
        reconcile()
    }

    public func startCalibration() {
        calibration = CalibrationSession()
        resetRetries()
        if source.isRunning { source.update(settings: effectiveSettings) }
        reconcile()
    }

    public func cancelCalibration() {
        guard calibration != nil else { return }
        calibration = nil
        if source.isRunning { source.update(settings: effectiveSettings) }
        reconcile()
    }

    public func applyCalibration() {
        guard let recommendation = calibration?.recommendation() else { return }
        calibration = nil
        settings.update {
            $0.detection.sensitivity = recommendation.sensitivity
            if let threshold = recommendation.thresholdDB { $0.detection.thresholdDB = threshold }
        }
        diagnostics.log("Calibration applied", category: "detection")
        settingsDidChange()
    }

    public func resetStatistics() {
        settings.update {
            $0.detectionCount = 0
            $0.lastDetection = nil
        }
        rejectedCount = 0
        lastCandidate = nil
        lastDisposition = nil
        onChange?()
    }

    /// Runs a synthetic thud through the real detector and the real playback route.
    @discardableResult
    public func simulateImpact() -> ImpactDisposition {
        let found: ImpactCandidate?
        if settings.settings.method == .sensor {
            var detector = MotionTapDetector(settings: settings.settings.detection)
            found = SyntheticMotion.tap().compactMap {
                detector.process(x: $0.x, y: $0.y, z: $0.z, time: $0.time)
            }.first
        } else {
            var detector = ImpactDetector(sampleRate: 48000, settings: settings.settings.detection)
            found = detector.process(SyntheticAudio.impact(sampleRate: 48000)).first
        }
        let disposition: ImpactDisposition
        if let candidate = found {
            if let reason = candidate.rejection {
                disposition = .rejected(reason)
            } else {
                disposition = .triggered(coordinator.trigger(.test))
            }
            lastCandidate = candidate
        } else {
            disposition = .rejected(.belowThreshold)
        }
        lastDisposition = disposition
        diagnostics.log("Simulated impact: \(disposition.description)", category: "test")
        onChange?()
        return disposition
    }

    // MARK: - System lifecycle

    public func systemWillSleep() {
        wakeTask?.cancel()
        wakeTask = nil
        suspensions.remove(.waking)
        suspensions.insert(.systemSleep)
        // Tests and calibration are interactive; they do not survive sleep.
        isListeningTest = false
        calibration = nil
        resetRetries()
        diagnostics.log("System going to sleep", category: "sleep")
        reconcile()
    }

    public func systemDidWake() {
        suspensions.remove(.systemSleep)
        // A display-sleep notice from before system sleep is stale after wake.
        suspensions.remove(.displaySleep)
        suspensions.insert(.waking)
        awaitingRecovery = wantsAudio
        lastRecovery = awaitingRecovery ? "Recovering…" : "Woke; monitoring was not enabled"
        resetRetries()
        diagnostics.log("System woke", category: "sleep")
        wakeTask?.cancel()
        wakeTask = scheduler.schedule(after: Self.wakeDelay) { [weak self] in
            guard let self else { return }
            self.wakeTask = nil
            self.suspensions.remove(.waking)
            self.reconcile()
        }
        // Release anything left over from before sleep; it is rebuilt after the delay.
        reconcile()
    }

    public func displayDidSleep() {
        guard settings.settings.pauseWhenDisplaySleeps else { return }
        suspensions.insert(.displaySleep)
        reconcile()
    }

    public func displayDidWake() {
        guard suspensions.remove(.displaySleep) != nil else { return }
        resetRetries()
        reconcile()
    }

    public func sessionDidResignActive() {
        suspensions.insert(.inactiveSession)
        reconcile()
    }

    public func sessionDidBecomeActive() {
        guard suspensions.remove(.inactiveSession) != nil else { return }
        resetRetries()
        reconcile()
    }

    /// Call periodically. Restarts a source that is "running" but silent, and
    /// notices permission changes made in System Settings.
    public func checkHealth() {
        if source.isRunning {
            if permission.status != .granted {
                reconcile()
                return
            }
            let reference = max(source.lastDataTime ?? startedAt, startedAt)
            // Audio that arrived after the start proves the source is healthy.
            if reference > startedAt, clock() - reference <= Self.stallTimeout {
                retryCount = 0
            }
            if clock() - reference > Self.stallTimeout {
                diagnostics.log("Detection input delivered no data; restarting", level: .warning, category: "detection")
                source.stop()
                scheduleRetry()
            }
        } else if status == .permissionDenied || status == .needsPermission {
            reconcile()
        }
    }

    /// Stops all work and releases the sensor or microphone. `start()` begins again.
    public func shutdown() {
        isShutDown = true
        wakeTask?.cancel()
        wakeTask = nil
        resetRetries()
        isListeningTest = false
        calibration = nil
        if source.isRunning { source.stop() }
        status = .off
        onChange?()
    }

    // MARK: - Core

    public func reconcile() {
        guard !isShutDown else { return }
        defer { onChange?() }

        let blocked: MonitoringStatus?
        if !wantsAudio {
            blocked = settings.settings.monitoringEnabled && isPaused ? .paused : .off
        } else if let reason = SuspensionReason.allCases.first(where: suspensions.contains) {
            blocked = .suspended(reason)
        } else if !settings.settings.detectionEnabled {
            blocked = .methodDisabled
        } else {
            switch permission.status {
            case .granted: blocked = nil
            case .notDetermined: blocked = .needsPermission
            case .denied, .restricted: blocked = .permissionDenied
            }
        }

        if let blocked {
            resetRetries()
            if source.isRunning { source.stop() }
            status = blocked
            if blocked == .needsPermission { requestPermission() }
            return
        }

        if source.isRunning {
            status = .active
            return
        }
        if retryTask != nil { return }
        if status == .failed, retryCount >= Self.retryDelays.count { return }
        attemptStart()
    }

    private func requestPermission() {
        guard !permissionRequestInFlight else { return }
        permissionRequestInFlight = true
        permission.request { [weak self] in
            guard let self else { return }
            self.permissionRequestInFlight = false
            // Avoid asking again in a loop if the system returned without a decision.
            if self.permission.status != .notDetermined { self.reconcile() }
        }
    }

    private func attemptStart() {
        do {
            try source.start(settings: effectiveSettings)
            startedAt = clock()
            status = .active
            // The attempt counter is cleared only by a deliberate reset or healthy audio.
            if awaitingRecovery {
                awaitingRecovery = false
                let time = ISO8601DateFormatter().string(from: date())
                lastRecovery = "Recovered after wake at \(time)"
                diagnostics.log("Monitoring recovered after wake", category: "sleep")
            } else {
                diagnostics.log("Detection started", category: "detection")
            }
        } catch {
            diagnostics.record(error, doing: "Starting detection", category: "detection")
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        guard retryTask == nil else { return }
        guard retryCount < Self.retryDelays.count else {
            status = .failed
            if awaitingRecovery {
                awaitingRecovery = false
                lastRecovery = "Recovery failed. Use Retry in Diagnostics."
            }
            diagnostics.log("Gave up starting detection", level: .error, category: "detection")
            onChange?()
            return
        }
        let delay = Self.retryDelays[retryCount]
        retryCount += 1
        status = .retrying(attempt: retryCount)
        retryTask = scheduler.schedule(after: delay) { [weak self] in
            guard let self else { return }
            self.retryTask = nil
            self.reconcile()
        }
        onChange?()
    }

    private func resetRetries() {
        retryTask?.cancel()
        retryTask = nil
        retryCount = 0
        if status == .failed { status = .off }
    }

    /// The audio device changed or the engine stopped on its own.
    private func handleInterruption() {
        guard !isShutDown else { return }
        diagnostics.log("Detection input changed; restarting", category: "detection")
        if source.isRunning { source.stop() }
        // The attempt counter is kept, so a device that keeps interrupting cannot loop forever.
        // Give the system a moment to finish reconfiguring.
        scheduleRetry()
    }

    private func handle(_ candidate: ImpactCandidate) {
        // Events already queued when detection stopped are dropped.
        guard !isShutDown, source.isRunning else { return }
        retryCount = 0

        var candidate = candidate
        let disposition: ImpactDisposition
        if coordinator.isDetectionSuppressed {
            disposition = .ignoredDuringPlayback
        } else if let reason = candidate.rejection {
            disposition = .rejected(reason)
        } else if settings.settings.detection.ignoreWhileTyping,
                  input.secondsSinceLastInput() < Self.inputWindow {
            candidate = candidate.rejected(.userInput)
            disposition = .rejected(.userInput)
        } else if calibration != nil {
            calibration?.add(candidate)
            disposition = .calibration
        } else if isListeningTest {
            disposition = .testOnly
        } else if settings.settings.monitoringEnabled, !isPaused {
            let outcome = coordinator.trigger(.detection)
            disposition = .triggered(outcome)
            // Hits swallowed by the cooldown are not counted as new events.
            if outcome != .coolingDown, outcome != .alreadyPlaying {
                let record = DetectionRecord(date: date(), peakDB: candidate.peakDB,
                                             riseDB: candidate.riseDB, note: outcome.description,
                                             peakG: candidate.peakG)
                settings.update {
                    $0.detectionCount += 1
                    $0.lastDetection = record
                }
                diagnostics.log("Impact detected: \(outcome.description)", category: "detection")
            }
        } else {
            return
        }

        if case .rejected = disposition { rejectedCount += 1 }
        lastCandidate = candidate
        lastDisposition = disposition
        onChange?()
    }
}
