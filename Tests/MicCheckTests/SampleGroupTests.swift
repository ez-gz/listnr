import Foundation
import XCTest
@testable import MicCheck

final class SampleGroupTests: XCTestCase {
    func testRecordingsOfTheSameMicAndEnvironmentCollapseIntoOneGroup() {
        let older = sample(microphoneID: "mic-1", environment: "Office", createdAt: Date(timeIntervalSince1970: 0))
        let newer = sample(microphoneID: "mic-1", environment: "Office", createdAt: Date(timeIntervalSince1970: 100))

        let groups = SampleGroup.grouping([older, newer])

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.current.id, newer.id)
        XCTAssertEqual(groups.first?.history.map(\.id), [older.id])
    }

    func testDifferentMicrophonesInTheSameEnvironmentStaySeparate() {
        let first = sample(microphoneID: "mic-1", environment: "Office", createdAt: Date(timeIntervalSince1970: 0))
        let second = sample(microphoneID: "mic-2", environment: "Office", createdAt: Date(timeIntervalSince1970: 0))

        let groups = SampleGroup.grouping([first, second])

        XCTAssertEqual(groups.count, 2)
        XCTAssertTrue(groups.allSatisfy { $0.history.isEmpty })
    }

    func testSameMicrophoneInDifferentEnvironmentsStaysSeparate() {
        let office = sample(microphoneID: "mic-1", environment: "Office", createdAt: Date(timeIntervalSince1970: 0))
        let kitchen = sample(microphoneID: "mic-1", environment: "Kitchen", createdAt: Date(timeIntervalSince1970: 0))

        let groups = SampleGroup.grouping([office, kitchen])

        XCTAssertEqual(groups.count, 2)
        XCTAssertTrue(groups.allSatisfy { $0.history.isEmpty })
    }

    private func sample(microphoneID: String, environment: String, createdAt: Date) -> MicrophoneSample {
        MicrophoneSample(
            id: UUID(),
            microphoneID: microphoneID,
            microphoneName: "Test Mic",
            recordingURL: URL(fileURLWithPath: "/tmp/\(UUID().uuidString).caf"),
            environment: environment,
            createdAt: createdAt,
            measurements: AudioMeasurements(
                noiseFloorDBFS: -48,
                speechLevelDBFS: -18,
                peakDBFS: -8,
                signalToNoiseDB: 30,
                clippingPercent: 0,
                dropoutPercent: 0,
                detailScore: 70,
                score: 75,
                summary: "Clean voice"
            ),
            manualRank: nil
        )
    }
}
