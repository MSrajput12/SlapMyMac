import AVFoundation

/// Accepts a file only if the playback engine's player can open it.
struct AVAudioInspector: AudioInspecting {
    func inspect(_ url: URL) throws -> InspectedAudio {
        let player = try AVAudioPlayer(contentsOf: url)
        return InspectedAudio(duration: player.duration)
    }
}
