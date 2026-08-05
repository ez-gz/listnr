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
                    explanation: "Speech level minus room-tone level, in dB. Linear 0–100 between "
                        + "\(Int(minimumUsefulSNR)) dB (barely usable) and \(Int(excellentSNR)) dB (clean)."
                ),
                Component(
                    id: "level",
                    name: "Voice level",
                    weight: voiceLevelWeight,
                    explanation: "Speech RMS in dBFS. Climbs from −50 dBFS, peaks at "
                        + "\(Int(idealVoiceLevel)) dBFS, then falls off as levels run hot toward clipping."
                ),
                Component(
                    id: "clipping",
                    name: "Clipping",
                    weight: clippingWeight,
                    explanation: "Percent of samples in a run of 2+ consecutive samples at ≥99% of full scale. "
                        + "Costs 20 points per 1% clipped."
                ),
                Component(
                    id: "dropouts",
                    name: "Dropouts",
                    weight: dropoutWeight,
                    explanation: "Percent of speech time in a silent run of 100 ms or more — true digital "
                        + "silence, not a natural pause. Costs 12 points per 1%."
                ),
                Component(
                    id: "detail",
                    name: "Detail",
                    weight: detailWeight,
                    explanation: "High-frequency energy relative to total signal energy, normalized for "
                        + "sample rate so higher-Fs interfaces aren't penalized for their format."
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
