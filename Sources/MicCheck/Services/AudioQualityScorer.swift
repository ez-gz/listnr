import Foundation

/// Pure, deterministic policy for turning extracted audio features into a score.
/// Signal extraction lives in `RecordingAnalyzer`; product judgment lives here.
struct AudioQualityScorer {
    struct Component: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let weight: Double
        let explanation: String
    }

    struct Configuration: Equatable, Sendable {
        let signalToNoiseWeight: Double
        let voiceLevelWeight: Double
        let clippingWeight: Double
        let dropoutWeight: Double
        let detailWeight: Double
        let minimumUsefulSNR: Double
        let excellentSNR: Double
        let quietVoiceLevel: Double
        let idealVoiceLevel: Double
        let hotVoiceLevel: Double

        static let voiceComparison = Configuration(
            signalToNoiseWeight: 0.50,
            voiceLevelWeight: 0.25,
            clippingWeight: 0.15,
            dropoutWeight: 0.05,
            detailWeight: 0.05,
            minimumUsefulSNR: 6,
            excellentSNR: 30,
            quietVoiceLevel: -30,
            idealVoiceLevel: -12,
            hotVoiceLevel: -8
        )

        var components: [Component] {
            [
                Component(
                    id: "snr",
                    name: "Voice vs. room noise",
                    weight: signalToNoiseWeight,
                    explanation: "Rewards a voice that stands clearly above the captured room tone."
                ),
                Component(
                    id: "level",
                    name: "Voice level",
                    weight: voiceLevelWeight,
                    explanation: "Rewards a strong, usable level without getting too hot."
                ),
                Component(
                    id: "clipping",
                    name: "Clipping",
                    weight: clippingWeight,
                    explanation: "Penalizes samples that hit the digital ceiling and distort."
                ),
                Component(
                    id: "dropouts",
                    name: "Dropouts",
                    weight: dropoutWeight,
                    explanation: "Penalizes suspiciously silent windows during the spoken phrase."
                ),
                Component(
                    id: "detail",
                    name: "Detail",
                    weight: detailWeight,
                    explanation: "Lightly rewards preserved short-term vocal detail."
                )
            ]
        }

        var totalWeight: Double {
            components.reduce(0) { $0 + $1.weight }
        }
    }

    let configuration: Configuration

    init(configuration: Configuration = .voiceComparison) {
        self.configuration = configuration
    }

    func evaluate(_ features: AudioFeatures) -> AudioMeasurements {
        let snrRange = configuration.excellentSNR - configuration.minimumUsefulSNR
        let snrScore = clamp(
            (features.signalToNoiseDB - configuration.minimumUsefulSNR) / snrRange * 100
        )

        let levelScore: Double
        if features.speechLevelDBFS < configuration.quietVoiceLevel {
            levelScore = clamp((features.speechLevelDBFS + 50) / 20 * 45)
        } else if features.speechLevelDBFS <= configuration.idealVoiceLevel {
            let usableRange = configuration.idealVoiceLevel - configuration.quietVoiceLevel
            levelScore = 45 + (
                (features.speechLevelDBFS - configuration.quietVoiceLevel) / usableRange * 55
            )
        } else {
            levelScore = clamp(
                100 - ((features.speechLevelDBFS - configuration.idealVoiceLevel) / 8 * 60)
            )
        }

        let clippingScore = clamp(100 - features.clippingPercent * 20)
        let dropoutScore = clamp(100 - features.dropoutPercent * 12)
        let breakdown = AudioScoreBreakdown(
            signalToNoise: snrScore,
            voiceLevel: levelScore,
            clipping: clippingScore,
            dropouts: dropoutScore,
            detail: features.detailScore
        )
        let total = Int((
            snrScore * configuration.signalToNoiseWeight
                + levelScore * configuration.voiceLevelWeight
                + clippingScore * configuration.clippingWeight
                + dropoutScore * configuration.dropoutWeight
                + features.detailScore * configuration.detailWeight
        ).rounded())

        var notes: [String] = []
        if features.signalToNoiseDB >= 24 { notes.append("clean voice") }
        else if features.signalToNoiseDB < 12 { notes.append("background noise") }
        if features.speechLevelDBFS < configuration.quietVoiceLevel { notes.append("low input level") }
        if features.speechLevelDBFS > configuration.hotVoiceLevel || features.clippingPercent > 0.1 {
            notes.append("clipping risk")
        }
        if features.dropoutPercent > 0.5 { notes.append("possible dropouts") }
        if notes.isEmpty { notes.append("balanced recording") }

        return AudioMeasurements(
            noiseFloorDBFS: features.noiseFloorDBFS,
            speechLevelDBFS: features.speechLevelDBFS,
            peakDBFS: features.peakDBFS,
            signalToNoiseDB: features.signalToNoiseDB,
            clippingPercent: features.clippingPercent,
            dropoutPercent: features.dropoutPercent,
            detailScore: features.detailScore,
            score: total,
            summary: notes.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " · "),
            breakdown: breakdown
        )
    }

    private func clamp(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}
