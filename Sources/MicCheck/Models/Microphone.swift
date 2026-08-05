import CoreAudio
import Foundation

struct Microphone: Identifiable, Hashable, Sendable {
    let id: String
    let deviceID: AudioDeviceID
    let name: String
}

struct AudioMeasurements: Codable, Equatable, Sendable {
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
