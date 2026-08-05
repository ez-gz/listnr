import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Screen {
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
        case environment = "By environment"

        var id: Self { self }
    }

    static let recordingDuration: TimeInterval = 9
    static let minimumRecordingDuration: TimeInterval = RecordingAnalyzer.minimumUsableDuration
    static let defaultPhrase = "Today I am checking which microphone makes my voice sound the clearest."
    private static let recordingPhraseKey = "recordingPhrase"
    private static let libraryScopeKey = "libraryScope"
    private static let rankingModeKey = "rankingMode"
    private static let selectedEnvironmentKey = "selectedEnvironment"

    private let deviceService = AudioDeviceService()
    private let recorder = AudioRecorder()
    private let analyzer = RecordingAnalyzer()
    private let localStore: LocalStore?
    private var player: AVAudioPlayer?
    private var recordingTask: Task<Void, Never>?

    var screen: Screen = .library
    var microphones: [Microphone] = []
    var samples: [MicrophoneSample] = []
    var selectedMicrophoneID: String?
    var environmentText = ""
    var selectedEnvironment: String? {
        didSet {
            if let selectedEnvironment {
                UserDefaults.standard.set(selectedEnvironment, forKey: Self.selectedEnvironmentKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.selectedEnvironmentKey)
            }
        }
    }
    var libraryScope: LibraryScope = .global {
        didSet { UserDefaults.standard.set(libraryScope.rawValue, forKey: Self.libraryScopeKey) }
    }
    var rankingMode: RankingMode = .quality {
        didSet { UserDefaults.standard.set(rankingMode.rawValue, forKey: Self.rankingModeKey) }
    }
    private(set) var recordingPhrase = defaultPhrase
    var isRecording = false
    var isFinishingRecording = false
    var recordingStartedAt: Date?
    var defaultInputID: AudioDeviceID?
    var statusMessage: String?
    var errorMessage: String?

    init() {
        var openedStore: LocalStore?
        var loadedSamples: [MicrophoneSample] = []
        var storageError: Error?
        do {
            let store = try LocalStore()
            openedStore = store
            loadedSamples = try store.loadSamples()
        } catch {
            storageError = error
        }
        localStore = openedStore
        samples = loadedSamples
        environmentText = loadedSamples.first?.environment ?? ""
        if let savedScope = UserDefaults.standard.string(forKey: Self.libraryScopeKey)
            .flatMap(LibraryScope.init(rawValue:)) {
            libraryScope = savedScope
        }
        if let savedMode = UserDefaults.standard.string(forKey: Self.rankingModeKey)
            .flatMap(RankingMode.init(rawValue:)) {
            rankingMode = savedMode
        }
        if libraryScope == .environment,
           let savedEnvironment = UserDefaults.standard.string(forKey: Self.selectedEnvironmentKey),
           loadedSamples.contains(where: { $0.environment == savedEnvironment }) {
            selectedEnvironment = savedEnvironment
        }
        if let savedPhrase = UserDefaults.standard.string(forKey: Self.recordingPhraseKey),
           !savedPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordingPhrase = savedPhrase
        }
        refreshMicrophones()
        if let storageError {
            errorMessage = storageError.localizedDescription
        }
    }

    var selectedMicrophone: Microphone? {
        microphones.first { $0.id == selectedMicrophoneID }
    }

    var availableEnvironments: [String] {
        Array(Set(samples.map(\.environment))).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    var displayedSamples: [MicrophoneSample] {
        let filtered = samples.filter { sample in
            guard libraryScope == .environment else { return true }
            guard let selectedEnvironment else { return true }
            return sample.environment == selectedEnvironment
        }

        switch rankingMode {
        case .quality:
            return filtered.sorted {
                if $0.measurements.score == $1.measurements.score {
                    return $0.createdAt > $1.createdAt
                }
                return $0.measurements.score > $1.measurements.score
            }
        case .personal:
            return filtered.sorted {
                let leftRank = libraryScope == .global ? $0.globalRank : $0.manualRank
                let rightRank = libraryScope == .global ? $1.globalRank : $1.manualRank
                switch (leftRank, rightRank) {
                case let (left?, right?) where left != right:
                    return left < right
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    if $0.measurements.score == $1.measurements.score {
                        return $0.createdAt > $1.createdAt
                    }
                    return $0.measurements.score > $1.measurements.score
                }
            }
        }
    }

    var canRecord: Bool {
        selectedMicrophone != nil
            && !normalizedEnvironment.isEmpty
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectEnvironment(_ environment: String?) {
        libraryScope = .environment
        selectedEnvironment = environment
        if environment == nil {
            rankingMode = .quality
        }
    }

    func useEnvironment(_ environment: String) {
        environmentText = environment
    }

    func selectLibraryScope(_ scope: LibraryScope) {
        libraryScope = scope
        selectedEnvironment = nil
        rankingMode = .quality
    }

    func updateRecordingPhrase(_ phrase: String) {
        let normalized = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        recordingPhrase = normalized
        UserDefaults.standard.set(normalized, forKey: Self.recordingPhraseKey)
        statusMessage = "Recording phrase updated."
    }

    func resetRecordingPhrase() {
        recordingPhrase = Self.defaultPhrase
        UserDefaults.standard.removeObject(forKey: Self.recordingPhraseKey)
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
        guard isRecording, !isFinishingRecording else { return }
        isFinishingRecording = true
        recordingTask?.cancel()
    }

    private func recordSample() async {
        guard let microphone = selectedMicrophone, !normalizedEnvironment.isEmpty else { return }
        guard let localStore else {
            errorMessage = "Local storage is unavailable, so the recording cannot be created."
            return
        }

        let sampleID = UUID()
        let environment = normalizedEnvironment
        do {
            guard await recorder.requestPermission() else {
                throw RecordingError.permissionDenied
            }
            let url = try localStore.recordingURL(sampleID: sampleID, microphone: microphone)
            try? FileManager.default.removeItem(at: url)
            isRecording = true
            recordingStartedAt = Date()
            statusMessage = nil
            errorMessage = nil
            screen = .recording
            defer {
                isRecording = false
                isFinishingRecording = false
                recordingStartedAt = nil
            }

            try await recorder.record(
                from: microphone,
                to: url,
                duration: Self.recordingDuration
            )
            isFinishingRecording = true
            let measurements = try analyzer.analyze(url)
            let sample = MicrophoneSample(
                id: sampleID,
                microphoneID: microphone.id,
                microphoneName: microphone.name,
                recordingURL: url,
                environment: environment,
                createdAt: Date(),
                measurements: measurements,
                manualRank: nil
            )
            try localStore.save(sample)
            samples.insert(sample, at: 0)
            if libraryScope == .environment {
                selectedEnvironment = environment
            }
            rankingMode = .quality
            statusMessage = "Saved a \(microphone.name) sample for \(environment)."
            screen = .library
        } catch {
            screen = .library
            errorMessage = error.localizedDescription
        }
    }

    func play(_ sample: MicrophoneSample) {
        do {
            player?.stop()
            player = try AVAudioPlayer(contentsOf: sample.recordingURL)
            player?.play()
        } catch {
            errorMessage = "The sample could not be played: \(error.localizedDescription)"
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
        let normalized = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != sample.environment else { return }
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

        var ordered = displayedSamples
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissMessage() {
        errorMessage = nil
        statusMessage = nil
    }

    private var normalizedEnvironment: String {
        environmentText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
