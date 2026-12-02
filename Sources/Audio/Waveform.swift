import Foundation

/// Builds a fixed number of peak bars from audio delivered in chunks.
public struct WaveformBuilder: Sendable {
    private let totalFrames: Int
    private var position = 0
    private var bins: [Float]

    public init(totalFrames: Int, bins: Int = 120) {
        self.totalFrames = max(totalFrames, 1)
        self.bins = Array(repeating: 0, count: max(bins, 1))
    }

    public mutating func append(_ samples: UnsafeBufferPointer<Float>) {
        for sample in samples {
            let index = min(bins.count - 1, Int(Double(position) / Double(totalFrames) * Double(bins.count)))
            let magnitude = abs(sample)
            if magnitude.isFinite, magnitude > bins[index] { bins[index] = magnitude }
            position += 1
        }
    }

    public mutating func append(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { append($0) }
    }

    /// Bars scaled so the loudest is 1.
    public func normalized() -> [Float] {
        guard let top = bins.max(), top > 0 else { return bins }
        return bins.map { $0 / top }
    }
}
