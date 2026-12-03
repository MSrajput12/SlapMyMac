import Foundation

@MainActor
public protocol AudioPlaying: AnyObject {
    var isPlaying: Bool { get }
    /// Called whenever playback ends, whether it finished, was stopped or was replaced.
    var onPlaybackEnded: (() -> Void)? { get set }
    /// Starts the file, replacing anything already playing.
    func play(url: URL, itemID: UUID, volume: Float) throws
    func stop()
}

public enum TriggerSource: String, Sendable {
    case detection, test, manual, preview
}

public enum TriggerOutcome: Equatable, Sendable {
    case played(UUID)
    case noActiveVoice
    case alreadyPlaying
    case coolingDown
    case failed

    public var description: String {
        switch self {
        case .played: return "Played the active voice"
        case .noActiveVoice: return "No active voice. Import audio first"
        case .alreadyPlaying: return "Ignored: audio is already playing"
        case .coolingDown: return "Ignored: cooldown is still running"
        case .failed: return "Playback failed"
        }
    }
}

/// The single route to audio output. Detections, tests, manual plays and
/// previews all pass through here, so they share one player and can never overlap.
@MainActor
public final class TriggerCoordinator {
    /// Detection stays muted this long after audio stops, so speakers cannot retrigger it.
    public static let echoGuard: TimeInterval = 0.6

    private let library: AudioLibraryManager
    private let player: AudioPlaying
    private let settings: SettingsManager
    private let diagnostics: DiagnosticsManager
    private let clock: () -> TimeInterval

    private var lastTrigger: TimeInterval?
    private var quietUntil: TimeInterval = 0
    public private(set) var lastPlaybackError: String?
    /// Called when playback starts or ends.
    public var onChange: (() -> Void)?

    public init(library: AudioLibraryManager, player: AudioPlaying, settings: SettingsManager,
                diagnostics: DiagnosticsManager, clock: @escaping () -> TimeInterval) {
        self.library = library
        self.player = player
        self.settings = settings
        self.diagnostics = diagnostics
        self.clock = clock
        player.onPlaybackEnded = { [weak self] in self?.playbackEnded() }
    }

    /// Call when the player reports that audio stopped.
    public func playbackEnded() {
        quietUntil = max(quietUntil, clock() + Self.echoGuard)
        onChange?()
    }

    public var isDetectionSuppressed: Bool {
        player.isPlaying || clock() < quietUntil
    }

    /// Detection and "test" triggers: respect cooldown and never interrupt audio.
    @discardableResult
    public func trigger(_ source: TriggerSource) -> TriggerOutcome {
        guard let item = library.activeItem else { return .noActiveVoice }
        let now = clock()
        if source == .detection || source == .test {
            if player.isPlaying { return .alreadyPlaying }
            if let lastTrigger, now - lastTrigger < settings.settings.detection.cooldown {
                return .coolingDown
            }
        }
        let outcome = start(item)
        if case .played = outcome, source == .detection || source == .test {
            lastTrigger = now
        }
        return outcome
    }

    /// Plays any library item, replacing current audio.
    @discardableResult
    public func preview(_ id: UUID) -> TriggerOutcome {
        guard let item = library.item(id) else { return .noActiveVoice }
        return start(item)
    }

    public func stop() {
        player.stop()
    }

    private func start(_ item: AudioItem) -> TriggerOutcome {
        do {
            try player.play(url: library.url(for: item), itemID: item.id,
                            volume: Float(settings.settings.volume))
            lastPlaybackError = nil
            onChange?()
            return .played(item.id)
        } catch {
            lastPlaybackError = DiagnosticsManager.describe(error)
            diagnostics.record(error, doing: "Playing item \(item.id.uuidString.prefix(8))", category: "playback")
            onChange?()
            return .failed
        }
    }
}
