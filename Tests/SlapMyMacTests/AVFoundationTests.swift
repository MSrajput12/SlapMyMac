// These tests need Apple's AVFoundation, so they run only on macOS (Xcode).
#if canImport(AVFoundation)
import AVFoundation
import XCTest
// The command-line package excludes the AVFoundation sources these tests cover.
#if !canImport(SlapMyMacCore)
final class AVFoundationTests: XCTestCase {
    /// Writes a one-second mono WAV tone.
    private func makeWave(in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("tone.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = 44100
        let samples = try XCTUnwrap(buffer.floatChannelData)[0]
        for i in 0..<44100 {
            samples[i] = Float(0.5 * sin(2 * Double.pi * 440 * Double(i) / 44100))
        }
        // The file is closed, and its header finalised, when it is released.
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        return url
    }

    func testInspectorReadsRealAudio() throws {
        let url = try makeWave(in: makeTemporaryDirectory())
        XCTAssertEqual(try AVAudioInspector().inspect(url).duration, 1, accuracy: 0.05)
    }

    func testInspectorRejectsCorruptAudio() throws {
        let url = try writeFile("broken.mp3", in: makeTemporaryDirectory(), contents: "not audio at all")
        XCTAssertThrowsError(try AVAudioInspector().inspect(url))
    }

    func testImporterAcceptsRealAudio() throws {
        let root = try makeTemporaryDirectory()
        let source = try makeWave(in: root)
        let report = AudioImporter(audioDirectory: root.appendingPathComponent("Audio"),
                                   inspector: AVAudioInspector()).run([source])
        XCTAssertEqual(report.imported.count, 1)
        XCTAssertTrue(report.skipped.isEmpty)
    }

    func testWaveformFromRealAudio() throws {
        let url = try makeWave(in: makeTemporaryDirectory())
        let bars = try XCTUnwrap(WaveformLoader.load(url: url, bins: 20))
        XCTAssertEqual(bars.count, 20)
        XCTAssertEqual(bars.max() ?? 0, 1, accuracy: 0.001)
    }
}
#endif
#endif
