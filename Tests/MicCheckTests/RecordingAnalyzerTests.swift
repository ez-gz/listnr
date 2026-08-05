import AVFoundation
import XCTest
@testable import MicCheck

final class RecordingAnalyzerTests: XCTestCase {
    func testCleanSignalScoresAboveNoisySignal() throws {
        let cleanURL = try makeRecording(noiseAmplitude: 0.002, speechAmplitude: 0.20, speechDuration: 2.0)
        let noisyURL = try makeRecording(noiseAmplitude: 0.08, speechAmplitude: 0.20, speechDuration: 2.0)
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
        let url = try makeRecording(noiseAmplitude: 0.002, speechAmplitude: 0.20, speechDuration: 0.5)
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertGreaterThan(measurements.signalToNoiseDB, 20)
        XCTAssertGreaterThan(measurements.score, 50)
    }

    func testTrailingSilenceDoesNotDiluteVoiceLevel() throws {
        // A speaker who pauses for several seconds before hitting "End Recording" shouldn't
        // be penalized: the analyzer should measure the voice off the active portion, not
        // the whole post-quiet segment.
        let withTrailingSilence = try makeRecording(
            noiseAmplitude: 0.002,
            speechAmplitude: 0.20,
            speechDuration: 3.0,
            trailingSilenceDuration: 3.0
        )
        let withoutTrailingSilence = try makeRecording(
            noiseAmplitude: 0.002,
            speechAmplitude: 0.20,
            speechDuration: 3.0,
            trailingSilenceDuration: 0
        )
        defer {
            try? FileManager.default.removeItem(at: withTrailingSilence)
            try? FileManager.default.removeItem(at: withoutTrailingSilence)
        }

        let analyzer = RecordingAnalyzer()
        let withTail = try analyzer.analyze(withTrailingSilence)
        let baseline = try analyzer.analyze(withoutTrailingSilence)

        XCTAssertEqual(withTail.signalToNoiseDB, baseline.signalToNoiseDB, accuracy: 1.0)
        XCTAssertLessThanOrEqual(abs(withTail.score - baseline.score), 3)
    }

    func testIsolatedLoudSampleIsNotTreatedAsClipping() throws {
        let url = try makeClippingRecording(clipRunLength: 1)
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertEqual(measurements.clippingPercent, 0)
    }

    func testSustainedCeilingRunIsTreatedAsClipping() throws {
        let url = try makeClippingRecording(clipRunLength: 40)
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertGreaterThan(measurements.clippingPercent, 0)
    }

    func testBriefGapIsNotTreatedAsDropout() throws {
        // A 40ms silent gap is a plausible consonant closure between words, not a glitch.
        let url = try makeDropoutRecording(gapDuration: 0.04)
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertEqual(measurements.dropoutPercent, 0)
    }

    func testSustainedGapIsTreatedAsDropout() throws {
        let url = try makeDropoutRecording(gapDuration: 0.3)
        defer { try? FileManager.default.removeItem(at: url) }

        let measurements = try RecordingAnalyzer().analyze(url)

        XCTAssertGreaterThan(measurements.dropoutPercent, 0)
    }

    func testDetailScoreIsConsistentAcrossSampleRates() throws {
        // The "detail" metric is a first-difference highpass; without normalizing its lag to
        // the sample rate, identical content reads as duller at a higher native sample rate,
        // unfairly penalizing microphones/interfaces that happen to capture at that rate.
        let url48k = try makeDetailRecording(sampleRate: 48_000)
        let url96k = try makeDetailRecording(sampleRate: 96_000)
        defer {
            try? FileManager.default.removeItem(at: url48k)
            try? FileManager.default.removeItem(at: url96k)
        }

        let analyzer = RecordingAnalyzer()
        let measurements48k = try analyzer.analyze(url48k)
        let measurements96k = try analyzer.analyze(url96k)

        XCTAssertEqual(measurements48k.detailScore, measurements96k.detailScore, accuracy: 8)
    }

    private func makeRecording(
        noiseAmplitude: Float,
        speechAmplitude: Float,
        speechDuration: TimeInterval,
        trailingSilenceDuration: TimeInterval = 0
    ) throws -> URL {
        let sampleRate = 48_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let quietFrames = Int(sampleRate * RecordingAnalyzer.quietDuration)
        let speechFrames = Int(sampleRate * speechDuration)
        let trailingFrames = Int(sampleRate * trailingSilenceDuration)
        let frameCount = AVAudioFrameCount(quietFrames + speechFrames + trailingFrames)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            let deterministicNoise = noiseAmplitude * sin(Float(2 * Double.pi * 1_700 * time))
            if frame < quietFrames {
                samples[frame] = deterministicNoise
            } else if frame < quietFrames + speechFrames {
                let voice = speechAmplitude * sin(Float(2 * Double.pi * 220 * time))
                samples[frame] = voice + deterministicNoise
            } else {
                samples[frame] = deterministicNoise
            }
        }

        return try write(buffer, format: format)
    }

    private func makeClippingRecording(clipRunLength: Int) throws -> URL {
        let sampleRate = 48_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let quietFrames = Int(sampleRate * RecordingAnalyzer.quietDuration)
        let speechFrames = Int(sampleRate * 1.0)
        let frameCount = AVAudioFrameCount(quietFrames + speechFrames)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            samples[frame] = 0.2 * sin(Float(2 * Double.pi * 220 * time))
        }

        if clipRunLength > 0 {
            let clipStart = quietFrames + speechFrames / 2
            for offset in 0..<clipRunLength {
                samples[clipStart + offset] = 1.0
            }
        }

        return try write(buffer, format: format)
    }

    private func makeDropoutRecording(gapDuration: TimeInterval) throws -> URL {
        let sampleRate = 48_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let quietFrames = Int(sampleRate * RecordingAnalyzer.quietDuration)
        let speechFrames = Int(sampleRate * 2.0)
        let frameCount = AVAudioFrameCount(quietFrames + speechFrames)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]

        let gapFrames = Int(sampleRate * gapDuration)
        let gapStart = quietFrames + speechFrames / 2
        let gapEnd = gapStart + gapFrames

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            if frame < quietFrames {
                samples[frame] = 0.002 * sin(Float(2 * Double.pi * 1_700 * time))
            } else if frame >= gapStart && frame < gapEnd {
                samples[frame] = 0
            } else {
                samples[frame] = 0.2 * sin(Float(2 * Double.pi * 220 * time))
            }
        }

        return try write(buffer, format: format)
    }

    private func makeDetailRecording(sampleRate: Double) throws -> URL {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let quietFrames = Int(sampleRate * RecordingAnalyzer.quietDuration)
        let speechFrames = Int(sampleRate * 2.0)
        let frameCount = AVAudioFrameCount(quietFrames + speechFrames)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let samples = buffer.floatChannelData![0]

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            if frame < quietFrames {
                samples[frame] = 0.002 * sin(Float(2 * Double.pi * 1_700 * time))
            } else {
                let voice = 0.2 * sin(Float(2 * Double.pi * 220 * time))
                let detail = 0.05 * sin(Float(2 * Double.pi * 6_000 * time))
                samples[frame] = voice + detail
            }
        }

        return try write(buffer, format: format)
    }

    private func write(_ buffer: AVAudioPCMBuffer, format: AVAudioFormat) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
}
