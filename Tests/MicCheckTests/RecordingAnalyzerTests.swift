import AVFoundation
import XCTest
@testable import MicCheck

final class RecordingAnalyzerTests: XCTestCase {
    func testCleanSignalScoresAboveNoisySignal() throws {
        let cleanURL = try makeRecording(noiseAmplitude: 0.002, speechAmplitude: 0.20)
        let noisyURL = try makeRecording(noiseAmplitude: 0.08, speechAmplitude: 0.20)
        defer {
            try? FileManager.default.removeItem(at: cleanURL)
            try? FileManager.default.removeItem(at: noisyURL)
        }

        let analyzer = RecordingAnalyzer()
        let clean = try analyzer.analyze(cleanURL)
        let noisy = try analyzer.analyze(noisyURL)

        XCTAssertGreaterThan(clean.score, noisy.score)
        XCTAssertGreaterThan(clean.signalToNoiseDB, noisy.signalToNoiseDB)
    }

    func testEarlyFinishedRecordingCanBeAnalyzed() throws {
        let url = try makeRecording(
            noiseAmplitude: 0.002,
            speechAmplitude: 0.20,
            duration: RecordingAnalyzer.minimumUsableDuration
        )
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertGreaterThan(measurements.signalToNoiseDB, 20)
        XCTAssertGreaterThan(measurements.score, 50)
    }

    private func makeRecording(
        noiseAmplitude: Float,
        speechAmplitude: Float,
        duration: TimeInterval = 4.0
    ) throws -> URL {
        let sampleRate = 48_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            let deterministicNoise = noiseAmplitude * sin(Float(2 * Double.pi * 1_700 * time))
            if time < RecordingAnalyzer.quietDuration {
                samples[frame] = deterministicNoise
            } else {
                let voice = speechAmplitude * sin(Float(2 * Double.pi * 220 * time))
                samples[frame] = voice + deterministicNoise
            }
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
}
