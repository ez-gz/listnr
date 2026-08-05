import XCTest
@testable import MicCheck

final class AudioQualityScorerTests: XCTestCase {
    func testPublishedWeightsSumToOne() {
        let configuration = AudioQualityScorer.Configuration.voiceComparison
        XCTAssertEqual(configuration.totalWeight, 1, accuracy: 0.000_001)
    }

    func testClippingLowersOtherwiseIdenticalScore() {
        let scorer = AudioQualityScorer()
        let clean = scorer.evaluate(features(clippingPercent: 0))
        let clipped = scorer.evaluate(features(clippingPercent: 4))

        XCTAssertGreaterThan(clean.score, clipped.score)
        XCTAssertEqual(clean.breakdown?.clipping, 100)
        XCTAssertEqual(clipped.breakdown?.clipping, 20)
    }

    func testSignalToNoiseIsTheLargestScoreComponent() {
        let components = AudioQualityScorer.Configuration.voiceComparison.components
        let signalToNoise = components.first { $0.id == "snr" }

        XCTAssertEqual(signalToNoise?.weight, 0.50)
        XCTAssertEqual(components.map(\.weight).max(), signalToNoise?.weight)
    }

    private func features(clippingPercent: Double) -> AudioFeatures {
        AudioFeatures(
            noiseFloorDBFS: -50,
            speechLevelDBFS: -18,
            peakDBFS: -6,
            signalToNoiseDB: 32,
            clippingPercent: clippingPercent,
            dropoutPercent: 0,
            detailScore: 70
        )
    }
}
