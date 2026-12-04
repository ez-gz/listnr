import CoreAudio
import Foundation

struct MicrophoneSource: Identifiable, Hashable, Sendable {
    let id: UInt32
    let name: String
}

struct Microphone: Identifiable, Hashable, Sendable {
    let id: String
    let deviceID: AudioDeviceID
    let name: String
    /// Selectable "directions" / profiles the device exposes (e.g. built-in mic data sources).
    var sources: [MicrophoneSource] = []
    var currentSourceID: UInt32? = nil
    var symbol: String = "mic.fill"
}

struct AudioMeasurements: Codable, Equatable, Sendable {
    // Missing in older recordings, which were always scored.
    var isScored: Bool? = nil

    static var unscored: AudioMeasurements {
        var value = AudioMeasurements(noiseFloorDBFS: 0, speechLevelDBFS: 0, peakDBFS: 0,
            signalToNoiseDB: 0, clippingPercent: 0, dropoutPercent: 0, detailScore: 0,
            score: 0, summary: "")
        value.isScored = false
        return value
    }

    let noiseFloorDBFS: Double
    let speechLevelDBFS: Double
    let peakDBFS: Double
    let signalToNoiseDB: Double
    let clippingPercent: Double
    let dropoutPercent: Double
    let detailScore: Double
    let score: Int
    let summary: String
    let breakdown: AudioScoreBreakdown?

    init(
        noiseFloorDBFS: Double,
        speechLevelDBFS: Double,
        peakDBFS: Double,
        signalToNoiseDB: Double,
        clippingPercent: Double,
        dropoutPercent: Double,
        detailScore: Double,
        score: Int,
        summary: String,
        breakdown: AudioScoreBreakdown? = nil
    ) {
        self.noiseFloorDBFS = noiseFloorDBFS
        self.speechLevelDBFS = speechLevelDBFS
        self.peakDBFS = peakDBFS
        self.signalToNoiseDB = signalToNoiseDB
        self.clippingPercent = clippingPercent
        self.dropoutPercent = dropoutPercent
        self.detailScore = detailScore
        self.score = score
        self.summary = summary
        self.breakdown = breakdown
    }
}

struct AudioScoreBreakdown: Codable, Equatable, Sendable {
    let signalToNoise: Double
    let voiceLevel: Double
    let clipping: Double
    let dropouts: Double
    let detail: Double
}

struct AudioFeatures: Equatable, Sendable {
    let noiseFloorDBFS: Double
    let speechLevelDBFS: Double
    let peakDBFS: Double
    let signalToNoiseDB: Double
    let clippingPercent: Double
    let dropoutPercent: Double
    let detailScore: Double
}

struct MicrophoneSample: Identifiable, Sendable, Equatable {
    let id: UUID
    let microphoneID: String
    let microphoneName: String
    let recordingURL: URL
    var environment: String
    let createdAt: Date
    let measurements: AudioMeasurements
    var manualRank: Int?
    var globalRank: Int? = nil
}

/// Every recording of the same microphone in the same environment, collapsed into one
/// entry: `current` is the most recent take, `history` holds older ones (newest first)
/// so re-recording a pairing doesn't clutter the library with duplicate rows.
struct SampleGroup: Identifiable, Equatable, Sendable {
    let current: MicrophoneSample
    let history: [MicrophoneSample]

    var id: String { "\(current.microphoneID)|\(current.environment)" }

    static func grouping(_ samples: [MicrophoneSample]) -> [SampleGroup] {
        let buckets = Dictionary(grouping: samples) { "\($0.microphoneID)|\($0.environment)" }
        return buckets.values.compactMap { versions -> SampleGroup? in
            let sorted = versions.sorted { $0.createdAt > $1.createdAt }
            guard let current = sorted.first else { return nil }
            return SampleGroup(current: current, history: Array(sorted.dropFirst()))
        }
    }
}
