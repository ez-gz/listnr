import Foundation
import XCTest
@testable import MicCheck

final class LocalStoreTests: XCTestCase {
    func testSamplesRoundTripWithEditableEnvironmentAndManualOrder() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MicCheckTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let first = sample(name: "Laptop Mic", environment: "Office", score: 78)
        let second = sample(name: "Headset", environment: "Office", score: 64)
        do {
            let store = try LocalStore(rootURL: rootURL)
            try store.save(first)
            try store.save(second)

            let loaded = try store.loadSamples()
            XCTAssertEqual(Set(loaded.map(\.id)), Set([first.id, second.id]))
            XCTAssertEqual(Set(loaded.map(\.environment)), ["Office"])

            try store.updateEnvironment(sampleID: first.id, environment: "Coffee shop — quiet")
            try store.saveEnvironmentOrder(sampleIDs: [second.id, first.id])
            try store.saveGlobalOrder(sampleIDs: [first.id, second.id])
        }

        let reopenedStore = try LocalStore(rootURL: rootURL)
        let reopened = try reopenedStore.loadSamples()
        XCTAssertEqual(reopened.first(where: { $0.id == first.id })?.environment, "Coffee shop — quiet")
        XCTAssertEqual(reopened.first(where: { $0.id == second.id })?.manualRank, 0)
        XCTAssertEqual(reopened.first(where: { $0.id == first.id })?.manualRank, 1)
        XCTAssertEqual(reopened.first(where: { $0.id == first.id })?.globalRank, 0)
        XCTAssertEqual(reopened.first(where: { $0.id == second.id })?.globalRank, 1)
    }

    func testDeletingASampleRemovesItPermanently() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MicCheckTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let keep = sample(name: "Laptop Mic", environment: "Office", score: 78)
        let removed = sample(name: "Headset", environment: "Office", score: 64)
        do {
            let store = try LocalStore(rootURL: rootURL)
            try store.save(keep)
            try store.save(removed)
            try store.delete(sampleID: removed.id)

            let loaded = try store.loadSamples()
            XCTAssertEqual(loaded.map(\.id), [keep.id])
        }

        let reopenedStore = try LocalStore(rootURL: rootURL)
        let reopened = try reopenedStore.loadSamples()
        XCTAssertEqual(reopened.map(\.id), [keep.id])
    }

    private func sample(name: String, environment: String, score: Int) -> MicrophoneSample {
        MicrophoneSample(
            id: UUID(),
            microphoneID: UUID().uuidString,
            microphoneName: name,
            recordingURL: URL(fileURLWithPath: "/tmp/\(UUID().uuidString).caf"),
            environment: environment,
            createdAt: Date(),
            measurements: AudioMeasurements(
                noiseFloorDBFS: -48,
                speechLevelDBFS: -18,
                peakDBFS: -8,
                signalToNoiseDB: 30,
                clippingPercent: 0,
                dropoutPercent: 0,
                detailScore: 70,
                score: score,
                summary: "Clean voice"
            ),
            manualRank: nil
        )
    }
}
