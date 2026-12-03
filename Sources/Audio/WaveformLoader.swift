import AVFoundation

/// Reads a file in blocks and returns normalised peak bars, or nil if the
/// format can be played but not decoded for drawing.
enum WaveformLoader {
    static func load(url: URL, bins: Int = 140) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32768)
        else { return nil }
        var builder = WaveformBuilder(totalFrames: Int(file.length), bins: bins)
        while file.framePosition < file.length {
            if Task.isCancelled { return nil }
            do {
                try file.read(into: buffer)
            } catch {
                return nil
            }
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            builder.append(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        }
        return builder.normalized()
    }
}
