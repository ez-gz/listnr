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

        let quietFrames = min(frameCount, Int(buffer.format.sampleRate * Self.quietDuration))
        guard quietFrames > 0, quietFrames < frameCount else { throw AnalysisError.emptyRecording }
        let noise = Array(mono[..<quietFrames])
        let speech = Array(mono[quietFrames...])

        let noiseDB = decibels(rms(noise))
        let speechDB = decibels(rms(speech))
        let peak = speech.map { abs($0) }.max() ?? 0
        let peakDB = decibels(Double(peak))
        let snr = max(0, speechDB - noiseDB)
        let clipping = percentage(speech.filter { abs($0) >= 0.98 }.count, of: speech.count)
        let dropouts = dropoutPercentage(speech, sampleRate: buffer.format.sampleRate)
        let detail = detailScore(speech)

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

    private func dropoutPercentage(_ samples: [Float], sampleRate: Double) -> Double {
        let windowSize = max(1, Int(sampleRate * 0.02))
        var silentFrames = 0
        var inspectedFrames = 0
        var start = 0
        while start + windowSize <= samples.count {
            let window = Array(samples[start..<(start + windowSize)])
            if rms(window) < 0.000_01 { silentFrames += windowSize }
            inspectedFrames += windowSize
            start += windowSize
        }
        return percentage(silentFrames, of: inspectedFrames)
    }

    private func detailScore(_ samples: [Float]) -> Double {
        guard samples.count > 1 else { return 0 }
        var signalEnergy = 0.0
        var differenceEnergy = 0.0
        for index in 1..<samples.count {
            let current = Double(samples[index])
            let previous = Double(samples[index - 1])
            signalEnergy += current * current
            let difference = current - previous
            differenceEnergy += difference * difference
        }
        guard signalEnergy > 0 else { return 0 }
        let normalizedDifference = sqrt(differenceEnergy / signalEnergy)
        return clamp((normalizedDifference - 0.02) / 0.18 * 100)
    }

    private func clamp(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}
