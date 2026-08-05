import AVFoundation
import Foundation

enum AnalysisError: LocalizedError {
    case emptyRecording
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .emptyRecording: return "The microphone produced an empty recording."
        case .unsupportedFormat: return "The recording format could not be analyzed."
        }
    }
}

struct RecordingAnalyzer {
    static let quietDuration: TimeInterval = 2
    static let minimumUsableDuration: TimeInterval = quietDuration + 0.5

    /// The first-difference "detail" metric is a highpass filter whose shape scales with
    /// sample rate, so it's normalized against this reference rather than always diffing
    /// adjacent samples — otherwise microphones/interfaces with a higher native sample rate
    /// read as duller purely because of their format, not their captured detail.
    private static let referenceSampleRate: Double = 48_000
    private static let voiceActivityWindowDuration: TimeInterval = 0.02
    /// Energy-VAD margin above the measured room tone before a window counts as speech
    /// rather than noise; in line with common energy-based VAD margins (~6-10 dB).
    private static let voiceActivityMarginDB: Double = 9
    /// Absolute floor below which a window is never "active speech" even if it happens to
    /// clear the relative margin above an unusually quiet noise floor.
    private static let minimumActiveLevelDBFS: Double = -60
    private static let digitalSilenceAmplitude: Double = 0.000_01
    /// A dropout must span this many consecutive silent windows (100 ms) before it counts,
    /// so ordinary consonant closures and inter-word gaps in speech aren't mistaken for glitches.
    private static let minimumDropoutRunWindows = 5
    /// Matches the consecutive-sample ("plateau") clipping detectors described in the audio
    /// QC literature: a single loud sample isn't clipping, a run of samples pinned near
    /// full-scale is.
    private static let clippingAmplitudeThreshold: Float = 0.99
    private static let minimumClippingRunLength = 2

    private let scorer: AudioQualityScorer

    init(scorer: AudioQualityScorer = AudioQualityScorer()) {
        self.scorer = scorer
    }

    func analyze(_ url: URL) throws -> AudioMeasurements {
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0 else { throw AnalysisError.emptyRecording }
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ) else { throw AnalysisError.unsupportedFormat }

        try file.read(into: buffer)
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else {
            throw AnalysisError.unsupportedFormat
        }

        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: frameCount)
        for channel in 0..<channelCount {
            for frame in 0..<frameCount {
                mono[frame] += channels[channel][frame] / Float(channelCount)
            }
        }

        let sampleRate = buffer.format.sampleRate
        let quietFrames = min(frameCount, Int(sampleRate * Self.quietDuration))
        guard quietFrames > 0, quietFrames < frameCount else { throw AnalysisError.emptyRecording }
        let noise = Array(mono[..<quietFrames])
        let speech = Array(mono[quietFrames...])

        let noiseDB = decibels(rms(noise))
        let windowSize = max(1, Int(sampleRate * Self.voiceActivityWindowDuration))
        let activity = analyzeWindows(speech, windowSize: windowSize, noiseFloorDB: noiseDB)

        // Score the level/detail off the windows that are actually speech, not the whole
        // post-quiet segment: if the speaker finishes early and the recording keeps rolling,
        // that trailing room tone would otherwise drag the measured voice level down and make
        // the SNR look worse than the take really is. Fall back to the raw segment only if we
        // never found anything that reads as active speech, so a silent take still scores low
        // for an honest reason instead of on an empty array.
        let activeSamples = activity.activeSegments.flatMap { $0 }
        let levelSamples = activeSamples.isEmpty ? speech : activeSamples
        let levelSegments = activeSamples.isEmpty ? [speech] : activity.activeSegments

        let speechDB = decibels(rms(levelSamples))
        let peak = speech.map { abs($0) }.max() ?? 0
        let peakDB = decibels(Double(peak))
        let snr = max(0, speechDB - noiseDB)
        let clipping = percentage(clippedSampleCount(speech), of: speech.count)
        let dropouts = percentage(activity.dropoutSampleCount, of: speech.count)
        let detail = detailScore(levelSegments, sampleRate: sampleRate)

        return scorer.evaluate(AudioFeatures(
            noiseFloorDBFS: noiseDB,
            speechLevelDBFS: speechDB,
            peakDBFS: peakDB,
            signalToNoiseDB: snr,
            clippingPercent: clipping,
            dropoutPercent: dropouts,
            detailScore: detail
        ))
    }

    private func rms(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1 * $1) }
        return sqrt(sum / Double(samples.count))
    }

    private func decibels(_ amplitude: Double) -> Double {
        20 * log10(max(amplitude, 0.000_001))
    }

    private func percentage(_ count: Int, of total: Int) -> Double {
        guard total > 0 else { return 0 }
        return Double(count) / Double(total) * 100
    }

    private struct WindowActivity {
        var activeSegments: [[Float]] = []
        var dropoutSampleCount = 0
    }

    /// Single pass over the speech segment that classifies each ~20ms window as active speech,
    /// ordinary quiet, or digital silence, then groups the results into contiguous runs so
    /// downstream metrics aren't computed across artificial splice points or on isolated blips.
    private func analyzeWindows(
        _ samples: [Float],
        windowSize: Int,
        noiseFloorDB: Double
    ) -> WindowActivity {
        guard windowSize > 0, samples.count >= windowSize else {
            return WindowActivity(activeSegments: samples.isEmpty ? [] : [samples])
        }

        var result = WindowActivity()
        var currentActiveSegment: [Float] = []
        var silentRun = 0

        func flushActiveSegment() {
            if !currentActiveSegment.isEmpty {
                result.activeSegments.append(currentActiveSegment)
            }
            currentActiveSegment = []
        }

        func flushSilentRun() {
            if silentRun >= Self.minimumDropoutRunWindows {
                result.dropoutSampleCount += silentRun * windowSize
            }
            silentRun = 0
        }

        var start = 0
        while start + windowSize <= samples.count {
            let window = Array(samples[start..<(start + windowSize)])
            let windowRMS = rms(window)
            let windowDB = decibels(windowRMS)
            let isActive = windowDB > noiseFloorDB + Self.voiceActivityMarginDB
                && windowDB > Self.minimumActiveLevelDBFS

            if isActive {
                currentActiveSegment.append(contentsOf: window)
            } else {
                flushActiveSegment()
            }

            if windowRMS < Self.digitalSilenceAmplitude {
                silentRun += 1
            } else {
                flushSilentRun()
            }

            start += windowSize
        }
        flushActiveSegment()
        flushSilentRun()
        return result
    }

    private func clippedSampleCount(_ samples: [Float]) -> Int {
        var count = 0
        var run = 0
        for sample in samples {
            if abs(sample) >= Self.clippingAmplitudeThreshold {
                run += 1
            } else {
                if run >= Self.minimumClippingRunLength { count += run }
                run = 0
            }
        }
        if run >= Self.minimumClippingRunLength { count += run }
        return count
    }

    private func detailScore(_ segments: [[Float]], sampleRate: Double) -> Double {
        let lag = max(1, Int((sampleRate / Self.referenceSampleRate).rounded()))
        var signalEnergy = 0.0
        var differenceEnergy = 0.0
        for segment in segments where segment.count > lag {
            for index in lag..<segment.count {
                let current = Double(segment[index])
                let previous = Double(segment[index - lag])
                signalEnergy += current * current
                let difference = current - previous
                differenceEnergy += difference * difference
            }
        }
        guard signalEnergy > 0 else { return 0 }
        let normalizedDifference = sqrt(differenceEnergy / signalEnergy)
        return clamp((normalizedDifference - 0.02) / 0.18 * 100)
    }

    private func clamp(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}
