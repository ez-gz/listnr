import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Screen: Equatable {
        case library
        case recording
    }

    enum RankingMode: String, CaseIterable, Identifiable {
        case quality = "Quality score"
        case personal = "My ranking"

        var id: Self { self }
    }

    enum LibraryScope: String, CaseIterable, Identifiable {
        case global = "Global"
        case environment = "By preset"

        var id: Self { self }
    }

    static let recordingDuration: TimeInterval = 9
    static let defaultPhrase = "Today I am checking which microphone makes my voice sound the clearest."
    private static let recordingPhraseKey = "recordingPhrase"
    private static let libraryScopeKey = "libraryScope"
    private static let rankingModeKey = "rankingMode"
    private static let selectedEnvironmentKey = "selectedEnvironment"

    private static let autoSwitchKey = "autoSwitch"
    private static let priorityKey = "micPriority"
    private static let preferredSourceKey = "micPreferredSource"

    private let defaults: UserDefaults
    private let deviceService = AudioDeviceService()
    private var cancelDeviceObserver: (() -> Void)?
    private var lastConnectedIDs: Set<String>?
    private let recorder = AudioRecorder()
    private let localStore: LocalStore?
    private var player: AVAudioPlayer?
    private var playerDelegate: PlaybackDelegate?
    private var recordingTask: Task<Void, Never>?

    var screen: Screen = .library
    var microphones: [Microphone] = []
    var samples: [MicrophoneSample] = []
    var playingSampleID: UUID?
    var selectedMicrophoneID: String?
    var environmentText: String { currentLocation.rawValue }
    var selectedEnvironment: String? {
        didSet {
            if let selectedEnvironment {
                defaults.set(selectedEnvironment, forKey: Self.selectedEnvironmentKey)
            } else {
                defaults.removeObject(forKey: Self.selectedEnvironmentKey)
            }
        }
    }
    var libraryScope: LibraryScope = .global {
        didSet { defaults.set(libraryScope.rawValue, forKey: Self.libraryScopeKey) }
    }
    var rankingMode: RankingMode = .personal {
        didSet { defaults.set(rankingMode.rawValue, forKey: Self.rankingModeKey) }
    }
    var betaScoring = false {
        didSet {
            defaults.set(betaScoring, forKey: "betaScoring")
            if !betaScoring { rankingMode = .personal }
        }
    }
    private(set) var currentLocation: LocationPreset = .quiet
    private(set) var locationPriorities: [String: [String]] = [:]
    private(set) var recordingPhrase = defaultPhrase
    var isRecording = false
    var isFinishingRecording = false
    var isCancellingRecording = false
    var recordingStartedAt: Date?
    var defaultInputID: AudioDeviceID?
    var statusMessage: String?
    var errorMessage: String?
    /// When on, plugging in / removing a mic activates the highest-priority connected one.
    var autoSwitch = true {
        didSet {
            defaults.set(autoSwitch, forKey: Self.autoSwitchKey)
            if autoSwitch { applyAutoSwitch() }
        }
    }
    /// Microphone UIDs, best first. Devices not listed sort after, by name.
    private(set) var priority: [String] = []
    /// Preferred direction/profile (data source ID) per microphone UID.
    private(set) var preferredSource: [String: UInt32] = [:]

    init(defaults: UserDefaults = .standard, store: LocalStore? = nil, connectDevices: Bool = true) {
        self.defaults = defaults
        betaScoring = defaults.bool(forKey: "betaScoring")
        currentLocation = LocationPreset.migrated(from: defaults.string(forKey: "currentLocation"))
        autoSwitch = defaults.object(forKey: Self.autoSwitchKey) as? Bool ?? true
        priority = defaults.stringArray(forKey: Self.priorityKey) ?? []
        let rawSources = defaults.dictionary(forKey: Self.preferredSourceKey) as? [String: Int] ?? [:]
        preferredSource = rawSources.mapValues { UInt32($0) }
        var openedStore: LocalStore?
        var loadedSamples: [MicrophoneSample] = []
        var storageError: Error?
        do {
            let store = try store ?? LocalStore()
            openedStore = store
            loadedSamples = try store.loadSamples()
            try store.migrateLocationPresets(loadedSamples)
        } catch {
            storageError = error
        }
        localStore = openedStore
        samples = loadedSamples.map { sample in
            var migrated = sample
            migrated.environment = LocationPreset.migrated(from: sample.environment).rawValue
            return migrated
        }
        if let savedScope = defaults.string(forKey: Self.libraryScopeKey)
            .flatMap({ $0 == "By environment" ? .environment : LibraryScope(rawValue: $0) }) {
            libraryScope = savedScope
        }
        if let savedMode = defaults.string(forKey: Self.rankingModeKey)
            .flatMap(RankingMode.init(rawValue:)) {
            rankingMode = savedMode
        }
        if libraryScope == .environment,
           let savedEnvironment = defaults.string(forKey: Self.selectedEnvironmentKey) {
            selectedEnvironment = LocationPreset.migrated(from: savedEnvironment).rawValue
        }
        if let savedPhrase = defaults.string(forKey: Self.recordingPhraseKey),
           !savedPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordingPhrase = savedPhrase
        }
        if !betaScoring { rankingMode = .personal }
        if priority.isEmpty { seedPriorityFromSamples() }
        migratePresetPriorities(legacySamples: loadedSamples)
        defaults.set(currentLocation.rawValue, forKey: "currentLocation")
        if connectDevices {
            refreshMicrophones()
            cancelDeviceObserver = deviceService.observeChanges { [weak self] in
                Task { @MainActor in self?.refreshMicrophones() }
            }
        }
        if let storageError {
            errorMessage = storageError.localizedDescription
        }
    }

    var selectedMicrophone: Microphone? {
        microphones.first { $0.id == selectedMicrophoneID }
    }

    var availableEnvironments: [String] {
        LocationPreset.allCases.map(\.rawValue)
    }

    /// Every recording, collapsed to one entry per (microphone, environment) pairing so
    /// re-recording the same setup doesn't produce duplicate rows in the ranked list.
    var displayedGroups: [SampleGroup] {
        let filtered = samples.filter { sample in
            guard libraryScope == .environment else { return true }
            guard let selectedEnvironment else { return true }
            return sample.environment == selectedEnvironment
        }
        let groups = SampleGroup.grouping(filtered)

        switch betaScoring ? rankingMode : .personal {
        case .quality:
            return groups.sorted {
                if $0.current.measurements.score == $1.current.measurements.score {
                    return $0.current.createdAt > $1.current.createdAt
                }
                return $0.current.measurements.score > $1.current.measurements.score
            }
        case .personal:
            return groups.sorted {
                let leftRank = libraryScope == .global ? $0.current.globalRank : $0.current.manualRank
                let rightRank = libraryScope == .global ? $1.current.globalRank : $1.current.manualRank
                switch (leftRank, rightRank) {
                case let (left?, right?) where left != right:
                    return left < right
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    if !betaScoring || $0.current.measurements.score == $1.current.measurements.score {
                        return $0.current.createdAt > $1.current.createdAt
                    }
                    return $0.current.measurements.score > $1.current.measurements.score
                }
            }
        }
    }

    var canRecord: Bool {
        selectedMicrophone != nil
            && !isRecording
            && recordingTask == nil
    }

    func refreshMicrophones() {
        do {
            let discovered = try deviceService.availableInputs()
            microphones = discovered
            defaultInputID = try? deviceService.defaultInputID()
            if !discovered.contains(where: { $0.id == selectedMicrophoneID }) {
                selectedMicrophoneID = discovered.first(where: { $0.deviceID == defaultInputID })?.id
                    ?? discovered.first?.id
            }
            errorMessage = nil
            let ids = Set(discovered.map(\.id))
            let changed = lastConnectedIDs != ids
            lastConnectedIDs = ids
            if changed { applyAutoSwitch() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Menu bar control

    var effectivePriority: [String] {
        locationPriorities[currentLocation.rawValue] ?? priority
    }

    var orderedMicrophones: [Microphone] {
        let order = effectivePriority
        return microphones.sorted { a, b in
            let ia = order.firstIndex(of: a.id) ?? Int.max
            let ib = order.firstIndex(of: b.id) ?? Int.max
            if ia != ib { return ia < ib }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var activeMicrophone: Microphone? {
        microphones.first { $0.deviceID == defaultInputID }
    }

    /// Makes `microphone` the system input and applies its preferred direction, if any.
    func activate(_ microphone: Microphone, source: UInt32? = nil) {
        do {
            if microphone.deviceID != defaultInputID {
                try deviceService.setDefaultInput(microphone)
                defaultInputID = microphone.deviceID
            }
            if let wanted = source ?? preferredSource[microphone.id],
               microphone.sources.contains(where: { $0.id == wanted }),
               deviceService.currentDataSource(of: microphone.deviceID) != wanted {
                try deviceService.setDataSource(wanted, of: microphone)
            }
            errorMessage = nil
            reloadMicrophonesQuietly()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Picks a direction/profile for a mic and remembers it for next time.
    func setSource(_ source: MicrophoneSource, for microphone: Microphone) {
        preferredSource[microphone.id] = source.id
        defaults.set(preferredSource.mapValues { Int($0) }, forKey: Self.preferredSourceKey)
        do {
            try deviceService.setDataSource(source.id, of: microphone)
            reloadMicrophonesQuietly()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func movePriority(_ microphone: Microphone, by delta: Int) {
        var order = orderedMicrophones.map(\.id)
        // Keep disconnected mics' relative slots by merging into the saved list.
        guard let index = order.firstIndex(of: microphone.id) else { return }
        let target = index + delta
        guard order.indices.contains(target) else { return }
        order.swapAt(index, target)
        let rest = effectivePriority.filter { !order.contains($0) }
        savePriority(order + rest, location: currentLocation.rawValue)
    }

    func applyAutoSwitch() {
        guard autoSwitch, let best = orderedMicrophones.first else { return }
        if best.deviceID != defaultInputID || preferredSource[best.id] != nil {
            activate(best)
        }
    }

    private func reloadMicrophonesQuietly() {
        if let discovered = try? deviceService.availableInputs() { microphones = discovered }
        defaultInputID = try? deviceService.defaultInputID()
    }

    private func seedPriorityFromSamples() {
        let ranked = samples.filter { $0.globalRank != nil }.sorted { $0.globalRank! < $1.globalRank! }
        for sample in ranked where !priority.contains(sample.microphoneID) {
            priority.append(sample.microphoneID)
        }
    }

    private func savePriority(_ order: [String], location: String?) {
        if let location {
            locationPriorities[location] = order
            defaults.set(locationPriorities, forKey: "presetPriorities")
        } else {
            priority = order
            defaults.set(priority, forKey: Self.priorityKey)
        }
        applyAutoSwitch()
    }

    private func migratePresetPriorities(legacySamples: [MicrophoneSample]) {
        if let saved = defaults.dictionary(forKey: "presetPriorities") as? [String: [String]] {
            for preset in LocationPreset.allCases {
                locationPriorities[preset.rawValue] = saved[preset.rawValue] ?? priority
            }
        } else {
            let legacy = defaults.dictionary(forKey: "locationPriorities") as? [String: [String]] ?? [:]
            let active = defaults.string(forKey: "currentLocation")
            // Keep the active legacy location's order first when folding locations into quiet.
            let names = [active].compactMap { $0 } + legacy.keys.sorted()
            for preset in LocationPreset.allCases {
                let matchingNames = names.filter { LocationPreset.migrated(from: $0) == preset }
                var order = matchingNames.flatMap { legacy[$0] ?? [] }
                order += legacySamples.filter {
                    LocationPreset.migrated(from: $0.environment) == preset && $0.manualRank != nil
                }.sorted { $0.manualRank! < $1.manualRank! }.map(\.microphoneID)
                order += priority
                var unique: [String] = []
                for id in order where !unique.contains(id) { unique.append(id) }
                locationPriorities[preset.rawValue] = unique
            }
        }
        defaults.set(locationPriorities, forKey: "presetPriorities")
        defaults.removeObject(forKey: "locations")
        defaults.removeObject(forKey: "locationPriorities")
    }

    func setLocation(_ location: LocationPreset) {
        currentLocation = location
        defaults.set(location.rawValue, forKey: "currentLocation")
        applyAutoSwitch()
    }

    func selectEnvironment(_ environment: String?) {
        libraryScope = .environment
        selectedEnvironment = environment.map { LocationPreset.migrated(from: $0).rawValue }
        if let environment { setLocation(LocationPreset.migrated(from: environment)) }
    }

    func selectLibraryScope(_ scope: LibraryScope) {
        libraryScope = scope
        selectedEnvironment = nil
        rankingMode = betaScoring ? .quality : .personal
    }

    func updateRecordingPhrase(_ phrase: String) {
        let normalized = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        recordingPhrase = normalized
        defaults.set(normalized, forKey: Self.recordingPhraseKey)
        statusMessage = "Recording phrase updated."
    }

    func resetRecordingPhrase() {
        recordingPhrase = Self.defaultPhrase
        defaults.removeObject(forKey: Self.recordingPhraseKey)
        statusMessage = "Recording phrase reset."
    }

    func startRecording() {
        guard canRecord else { return }
        recordingTask = Task { [weak self] in
            guard let self else { return }
            await self.recordSample()
            self.recordingTask = nil
        }
    }

    func endRecording() {
        guard isRecording, !isFinishingRecording, !isCancellingRecording else { return }
        isFinishingRecording = true
        recordingTask?.cancel()
    }

    /// Stops and discards the in-progress take: no analysis, no save, nothing added to the
    /// library. Unlike `endRecording()`, this is available immediately — it doesn't need the
    /// minimum room-tone window since it never has to produce a real measurement.
    func cancelRecording() {
        guard isRecording, !isFinishingRecording, !isCancellingRecording else { return }
        isCancellingRecording = true
        recordingTask?.cancel()
    }

    private func recordSample() async {
        guard let microphone = selectedMicrophone else { return }
        guard let localStore else {
            errorMessage = "Local storage is unavailable, so the recording cannot be created."
            return
        }

        stopPlayback()
        let sampleID = UUID()
        let environment = currentLocation.rawValue
        let shouldScore = betaScoring
        var recordingURL: URL?
        do {
            guard await recorder.requestPermission() else {
                throw RecordingError.permissionDenied
            }
            let url = try localStore.recordingURL(sampleID: sampleID, microphone: microphone)
            recordingURL = url
            try? FileManager.default.removeItem(at: url)
            isRecording = true
            recordingStartedAt = Date()
            statusMessage = nil
            errorMessage = nil
            screen = .recording
            defer {
                isRecording = false
                isFinishingRecording = false
                isCancellingRecording = false
                recordingStartedAt = nil
            }

            try await recorder.record(
                from: microphone,
                to: url,
                duration: Self.recordingDuration
            )

            if isCancellingRecording {
                try? FileManager.default.removeItem(at: url)
                statusMessage = "Recording canceled."
                screen = .library
                return
            }

            isFinishingRecording = true
            let measurements: AudioMeasurements
            if shouldScore {
                measurements = try await Task.detached(priority: .userInitiated) {
                    do {
                        return try RecordingAnalyzer().analyze(url)
                    } catch AnalysisError.emptyRecording {
                        return AudioMeasurements.unscored
                    }
                }.value
            } else {
                measurements = .unscored
            }
            // Re-recording the same mic in the same room supersedes the previous take rather
            // than starting fresh, so it inherits that take's place in the manual ordering.
            let previousVersion = samples
                .filter { $0.microphoneID == microphone.id && $0.environment == environment }
                .max { $0.createdAt < $1.createdAt }
            let sample = MicrophoneSample(
                id: sampleID,
                microphoneID: microphone.id,
                microphoneName: microphone.name,
                recordingURL: url,
                environment: environment,
                createdAt: Date(),
                measurements: measurements,
                manualRank: previousVersion?.manualRank,
                globalRank: previousVersion?.globalRank
            )
            try localStore.save(sample)
            samples.insert(sample, at: 0)
            if libraryScope == .environment {
                selectedEnvironment = environment
            }
            rankingMode = betaScoring ? .quality : .personal
            statusMessage = "Saved a \(microphone.name) sample for \(environment)."
            screen = .library
        } catch {
            if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
            screen = .library
            errorMessage = error.localizedDescription
        }
    }

    func play(_ sample: MicrophoneSample) {
        if playingSampleID == sample.id {
            stopPlayback()
            return
        }
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: sample.recordingURL)
            let delegate = PlaybackDelegate { [weak self] in
                self?.handlePlaybackFinished(sampleID: sample.id)
            }
            newPlayer.delegate = delegate
            player?.stop()
            player = newPlayer
            playerDelegate = delegate
            playingSampleID = sample.id
            newPlayer.play()
        } catch {
            errorMessage = "The sample could not be played: \(error.localizedDescription)"
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playerDelegate = nil
        playingSampleID = nil
    }

    private func handlePlaybackFinished(sampleID: UUID) {
        guard playingSampleID == sampleID else { return }
        stopPlayback()
    }

    func delete(_ sample: MicrophoneSample) {
        if playingSampleID == sample.id {
            stopPlayback()
        }
        do {
            try localStore?.delete(sampleID: sample.id)
            try? FileManager.default.removeItem(at: sample.recordingURL)
            samples.removeAll { $0.id == sample.id }
            if let selectedEnvironment, !availableEnvironments.contains(selectedEnvironment) {
                self.selectedEnvironment = nil
            }
            statusMessage = "Deleted the \(sample.microphoneName) recording."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func use(_ sample: MicrophoneSample) {
        guard let microphone = microphones.first(where: { $0.id == sample.microphoneID }) else {
            errorMessage = "\(sample.microphoneName) is not currently connected."
            return
        }
        do {
            try deviceService.setDefaultInput(microphone)
            defaultInputID = microphone.deviceID
            statusMessage = "\(microphone.name) is now the macOS default input. Individual apps may override it."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateEnvironment(for sample: MicrophoneSample, to newValue: String) {
        guard let preset = LocationPreset(rawValue: newValue), preset.rawValue != sample.environment else { return }
        let normalized = preset.rawValue
        do {
            try localStore?.updateEnvironment(sampleID: sample.id, environment: normalized)
            if let index = samples.firstIndex(where: { $0.id == sample.id }) {
                samples[index].environment = normalized
                samples[index].manualRank = nil
            }
            if selectedEnvironment == sample.environment {
                selectedEnvironment = normalized
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reorderSample(draggedID: UUID, before targetID: UUID) {
        guard rankingMode == .personal, draggedID != targetID else { return }
        if libraryScope == .environment, selectedEnvironment == nil { return }

        var ordered = displayedGroups.map(\.current)
        guard
            let source = ordered.firstIndex(where: { $0.id == draggedID }),
            let originalTarget = ordered.firstIndex(where: { $0.id == targetID })
        else { return }

        let moved = ordered.remove(at: source)
        guard let target = ordered.firstIndex(where: { $0.id == targetID }) else { return }
        let destination = source < originalTarget ? target + 1 : target
        ordered.insert(moved, at: destination)

        for (rank, item) in ordered.enumerated() {
            if let sampleIndex = samples.firstIndex(where: { $0.id == item.id }) {
                if libraryScope == .global {
                    samples[sampleIndex].globalRank = rank
                } else {
                    samples[sampleIndex].manualRank = rank
                }
            }
        }

        do {
            if libraryScope == .global {
                try localStore?.saveGlobalOrder(sampleIDs: ordered.map(\.id))
            } else {
                try localStore?.saveEnvironmentOrder(sampleIDs: ordered.map(\.id))
            }
            var microphoneOrder: [String] = []
            for sample in ordered where !microphoneOrder.contains(sample.microphoneID) {
                microphoneOrder.append(sample.microphoneID)
            }
            let location = libraryScope == .global ? nil : selectedEnvironment
            let previous = location.flatMap { locationPriorities[$0] } ?? priority
            savePriority(microphoneOrder + previous.filter { !microphoneOrder.contains($0) }, location: location)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissMessage() {
        errorMessage = nil
        statusMessage = nil
    }
}

private final class PlaybackDelegate: NSObject, AVAudioPlayerDelegate {
    private let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            onFinish()
        }
    }
}
