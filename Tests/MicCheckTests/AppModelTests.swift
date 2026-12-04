import XCTest
@testable import MicCheck

final class AppModelTests: XCTestCase {
    @MainActor
    func testPresetsHaveIndependentPersistentPriorityWithoutRecordings() throws {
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
        model.setLocation(.quiet)
        model.movePriority(a, by: -1)
        XCTAssertEqual(model.effectivePriority, ["a", "b", "offline"])
        model.setLocation(.loud)
        XCTAssertEqual(model.orderedMicrophones.map(\.id), ["b", "a"])
        model.setLocation(.quiet)
        let reopened = AppModel(defaults: defaults, store: store, connectDevices: false)
        reopened.microphones = [a, b]
        XCTAssertTrue(reopened.samples.isEmpty)
        XCTAssertEqual(reopened.availableEnvironments, ["quiet", "loud"])
        XCTAssertEqual(reopened.currentLocation, .quiet)
        XCTAssertEqual(reopened.orderedMicrophones.map(\.id), ["a", "b"])
        reopened.setLocation(.loud)
        XCTAssertEqual(reopened.orderedMicrophones.map(\.id), ["b", "a"])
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
            recordingURL: directory.appendingPathComponent("a.caf"), environment: "quiet",
            createdAt: Date(), measurements: .unscored)
        let second = MicrophoneSample(id: UUID(), microphoneID: "b", microphoneName: "Bravo",
            recordingURL: directory.appendingPathComponent("b.caf"), environment: "quiet",
            createdAt: Date().addingTimeInterval(-1), measurements: .unscored)
        try store.save(first)
        try store.save(second)
        model.samples = [first, second]
        model.selectEnvironment("quiet")
        model.reorderSample(draggedID: second.id, before: first.id)
        XCTAssertEqual(model.effectivePriority, ["b", "a"])
        XCTAssertEqual(try store.loadSamples().first { $0.id == second.id }?.manualRank, 0)
        model.betaScoring = true
        model.rankingMode = .quality
        model.betaScoring = false
        XCTAssertEqual(model.rankingMode, .personal)
        XCTAssertFalse(try XCTUnwrap(store.loadSamples().first).measurements.isScored ?? true)
    }
    @MainActor
    func testLegacyLocationsRecordingsAndRankingsMigrateAndStayStable() throws {
        let suite = "MicCheckTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set(false, forKey: "autoSwitch")
        defaults.set(["global", "a"], forKey: "micPriority")
        defaults.set(["Office", "Cafe"], forKey: "locations")
        defaults.set("Office", forKey: "currentLocation")
        defaults.set("By environment", forKey: "libraryScope")
        defaults.set("Cafe", forKey: "selectedEnvironment")
        defaults.set(["Office": ["b", "a", "offline"], "Cafe": ["c", "b"], "loud": ["a", "b"]],
                     forKey: "locationPriorities")
        let store = try LocalStore(rootURL: directory)
        let office = MicrophoneSample(id: UUID(), microphoneID: "a", microphoneName: "Alpha",
            recordingURL: directory.appendingPathComponent("a.caf"), environment: "Office",
            createdAt: Date(), measurements: .unscored, manualRank: 0)
        let loud = MicrophoneSample(id: UUID(), microphoneID: "b", microphoneName: "Bravo",
            recordingURL: directory.appendingPathComponent("b.caf"), environment: " \nLOUD\t ",
            createdAt: Date(), measurements: .unscored, manualRank: 1)
        try store.save(office)
        try store.save(loud)
        let model = AppModel(defaults: defaults, store: store, connectDevices: false)
        XCTAssertEqual(model.currentLocation, .quiet)
        XCTAssertEqual(model.selectedEnvironment, "quiet")
        XCTAssertEqual(model.libraryScope, .environment)
        XCTAssertEqual(model.effectivePriority, ["b", "a", "offline", "c", "global"])
        model.setLocation(.loud)
        XCTAssertEqual(model.effectivePriority, ["a", "b", "global"])
        let migrated = try store.loadSamples()
        XCTAssertEqual(migrated.first { $0.id == office.id }?.environment, "quiet")
        XCTAssertEqual(migrated.first { $0.id == loud.id }?.environment, "loud")
        XCTAssertEqual(migrated.first { $0.id == office.id }?.recordingURL, office.recordingURL)
        XCTAssertEqual(migrated.first { $0.id == loud.id }?.manualRank, 1)
        let reopened = AppModel(defaults: defaults, store: store, connectDevices: false)
        XCTAssertEqual(reopened.currentLocation, .loud)
        XCTAssertEqual(reopened.effectivePriority, model.effectivePriority)
        XCTAssertNil(defaults.object(forKey: "locations"))
        XCTAssertNil(defaults.object(forKey: "locationPriorities"))
        XCTAssertEqual(try store.loadSamples(), migrated)
    }

    @MainActor
    func testUnknownLocationAndMalformedLegacyPrioritiesUseQuiet() throws {
        let suite = "MicCheckTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set(false, forKey: "autoSwitch")
        defaults.set("Unknown", forKey: "currentLocation")
        defaults.set(["Office": 42], forKey: "locationPriorities")
        defaults.set(["a"], forKey: "micPriority")
        let model = AppModel(defaults: defaults, store: try LocalStore(rootURL: directory), connectDevices: false)
        XCTAssertEqual(model.currentLocation, .quiet)
        XCTAssertEqual(model.effectivePriority, ["a"])
        model.setLocation(.loud)
        XCTAssertEqual(model.effectivePriority, ["a"])
        XCTAssertEqual(model.environmentText, "loud")
    }

}
