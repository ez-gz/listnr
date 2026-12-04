import XCTest
@testable import MicCheck

final class AppModelTests: XCTestCase {
    @MainActor
    func testLocationsAndPriorityPersistWithoutRecordings() throws {
        let suite = "MicCheckTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set(false, forKey: "autoSwitch")
        defaults.set(["b", "a", "offline"], forKey: "micPriority")
        defaults.set(AppModel.RankingMode.quality.rawValue, forKey: "rankingMode")
        let store = try LocalStore(rootURL: directory)
        let model = AppModel(defaults: defaults, store: store, connectDevices: false)
        let a = Microphone(id: "a", deviceID: 1, name: "Alpha")
        let b = Microphone(id: "b", deviceID: 2, name: "Bravo")
        model.microphones = [a, b]
        XCTAssertFalse(model.betaScoring)
        XCTAssertEqual(model.rankingMode, .personal)
        XCTAssertEqual(model.orderedMicrophones.map(\.id), ["b", "a"])
        model.addLocation(" Office \n")
        model.movePriority(a, by: -1)
        XCTAssertEqual(model.effectivePriority, ["a", "b", "offline"])
        model.setLocation(nil)
        XCTAssertEqual(model.orderedMicrophones.map(\.id), ["b", "a"])
        model.setLocation("Office")
        let reopened = AppModel(defaults: defaults, store: store, connectDevices: false)
        reopened.microphones = [a, b]
        XCTAssertTrue(reopened.samples.isEmpty)
        XCTAssertEqual(reopened.availableEnvironments, ["Office"])
        XCTAssertEqual(reopened.currentLocation, "Office")
        XCTAssertEqual(reopened.orderedMicrophones.map(\.id), ["a", "b"])
    }

    @MainActor
    func testLibraryRankingUpdatesLocationPriorityAndBetaCanBeDisabled() throws {
        let suite = "MicCheckTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set(false, forKey: "autoSwitch")
        let store = try LocalStore(rootURL: directory)
        let model = AppModel(defaults: defaults, store: store, connectDevices: false)
        let first = MicrophoneSample(id: UUID(), microphoneID: "a", microphoneName: "Alpha",
            recordingURL: directory.appendingPathComponent("a.caf"), environment: "Office",
            createdAt: Date(), measurements: .unscored)
        let second = MicrophoneSample(id: UUID(), microphoneID: "b", microphoneName: "Bravo",
            recordingURL: directory.appendingPathComponent("b.caf"), environment: "Office",
            createdAt: Date().addingTimeInterval(-1), measurements: .unscored)
        try store.save(first)
        try store.save(second)
        model.samples = [first, second]
        model.selectEnvironment("Office")
        model.reorderSample(draggedID: second.id, before: first.id)
        XCTAssertEqual(model.effectivePriority, ["b", "a"])
        XCTAssertEqual(try store.loadSamples().first { $0.id == second.id }?.manualRank, 0)
        model.betaScoring = true
        model.rankingMode = .quality
        model.betaScoring = false
        XCTAssertEqual(model.rankingMode, .personal)
        XCTAssertFalse(try XCTUnwrap(store.loadSamples().first).measurements.isScored ?? true)
    }
}
