import AVFoundation
import Combine

enum PlaybackError: Error {
    case missingFile
    case couldNotStart
}

/// The app's only audio output. It owns at most one `AVAudioPlayer`, so two
/// voices can never play at once. Output follows the Mac's current device.
@MainActor
final class AudioPlaybackEngine: NSObject, ObservableObject, AudioPlaying {
    @Published private(set) var playingID: UUID?
    @Published private(set) var progress: Double = 0
    @Published private(set) var isPaused = false

    var onPlaybackEnded: (() -> Void)?
    /// Called when decoding fails part way through a file.
    var onDecodeError: ((Error?) -> Void)?

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var silentTicks = 0

    var isPlaying: Bool { player != nil && !isPaused }

    func play(url: URL, itemID: UUID, volume: Float) throws {
        stop()
        guard FileManager.default.fileExists(atPath: url.path) else { throw PlaybackError.missingFile }
        let next = try AVAudioPlayer(contentsOf: url)
        next.delegate = self
        next.volume = volume
        next.prepareToPlay()
        guard next.play() else { throw PlaybackError.couldNotStart }
        player = next
        playingID = itemID
        progress = 0
        isPaused = false
        startProgressTimer()
    }

    func pause() {
        guard let player, !isPaused else { return }
        player.pause()
        isPaused = true
        stopProgressTimer()
        onPlaybackEnded?()
    }

    func resume() {
        guard let player, isPaused else { return }
        if player.play() {
            isPaused = false
            startProgressTimer()
        } else {
            stop()
        }
    }

    func stop() {
        guard let current = player else { return }
        current.delegate = nil
        current.stop()
        finish()
    }

    func setVolume(_ volume: Float) {
        player?.volume = volume
    }

    /// Releases the player and timer.
    func shutdown() {
        stop()
        stopProgressTimer()
    }

    private func finish() {
        stopProgressTimer()
        player = nil
        playingID = nil
        progress = 0
        isPaused = false
        onPlaybackEnded?()
    }

    private func startProgressTimer() {
        stopProgressTimer()
        silentTicks = 0
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func tick() {
        guard let player, !isPaused else { return }
        if player.isPlaying {
            silentTicks = 0
            progress = player.duration > 0 ? min(1, player.currentTime / player.duration) : 0
        } else {
            // Safety net for an output device that vanished without a callback.
            silentTicks += 1
            if silentTicks > 20 { stop() }
        }
    }

    private func playerFinished(_ id: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == id else { return }
        finish()
    }
}

extension AudioPlaybackEngine: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.playerFinished(id) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            self?.onDecodeError?(error)
            self?.playerFinished(id)
        }
    }
}
