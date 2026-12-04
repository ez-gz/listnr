import AVFoundation
import XCTest
@testable import MicCheck

final class RecordingWriterTests: XCTestCase {
    func testFinishedRecordingCanBeReadWhileWriterIsStillAlive() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = buffer.frameCapacity
        for frame in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![0][frame] = 0.25 * sin(Float(frame) * 0.03)
        }
        let writer = try RecordingWriter(url: url, format: format)
        writer.write(buffer)
        try writer.finish()
        let saved = try AVAudioFile(forReading: url)
        XCTAssertEqual(saved.length, 4_800)
        let read = AVAudioPCMBuffer(pcmFormat: saved.processingFormat, frameCapacity: 4_800)!
        try saved.read(into: read)
        XCTAssertEqual(read.floatChannelData![0][50], buffer.floatChannelData![0][50], accuracy: 0.0001)
        // A callback arriving after stop cannot append to the finalized file.
        writer.write(buffer)
        try writer.finish()
        XCTAssertEqual(try AVAudioFile(forReading: url).length, 4_800)
    }
}
