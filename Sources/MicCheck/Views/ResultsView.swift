import SwiftUI

struct SampleLibraryView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your microphone library")
                        .font(.title3.weight(.semibold))
                    Text("Score automatically, then arrange the order you trust.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Scope", selection: libraryScope) {
                    ForEach(AppModel.LibraryScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
            }

            if model.libraryScope == .environment {
                environmentFilters
            }

            if canChooseRanking {
                HStack {
                    Text(rankingContextLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Order", selection: rankingMode) {
                        ForEach(AppModel.RankingMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
            }

            if model.samples.isEmpty {
                ContentUnavailableView(
                    "No samples yet",
                    systemImage: "waveform",
                    description: Text("Record one above to establish a baseline for this environment.")
                )
                .frame(maxWidth: .infinity, minHeight: 190)
            } else if model.libraryScope == .environment && model.selectedEnvironment == nil {
                groupedLibrary
            } else if model.displayedSamples.isEmpty {
                ContentUnavailableView(
                    "No samples here",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Choose another environment or record a new sample.")
                )
                .frame(maxWidth: .infinity, minHeight: 170)
            } else {
                rankedLibrary
            }
        }
    }

    private var canChooseRanking: Bool {
        model.libraryScope == .global || model.selectedEnvironment != nil
    }

    private var rankingContextLabel: String {
        if model.libraryScope == .global {
            return "Ranking every sample across every environment"
        }
        return "Ranking only \(model.selectedEnvironment ?? "this environment")"
    }

    private var environmentFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton("Grouped overview", environment: nil)
                ForEach(model.availableEnvironments, id: \.self) { environment in
                    filterButton(environment, environment: environment)
                }
            }
        }
    }

    private var groupedLibrary: some View {
        VStack(spacing: 18) {
            ForEach(model.availableEnvironments, id: \.self) { environment in
                let samples = locallySortedSamples(in: environment)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(environment)
                            .font(.headline)
                        Text("\(samples.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open local ranking") {
                            model.selectEnvironment(environment)
                            model.rankingMode = .personal
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                    ForEach(Array(samples.enumerated()), id: \.element.id) { index, sample in
                        sampleRow(sample, position: index + 1, isDraggable: false)
                    }
                }
            }
        }
    }

    private var rankedLibrary: some View {
        VStack(spacing: 8) {
            if model.rankingMode == .personal {
                HStack(spacing: 7) {
                    Image(systemName: "line.3.horizontal")
                    Text("Drag rows into your preferred order. Changes save immediately.")
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 3)
            }

            ForEach(Array(model.displayedSamples.enumerated()), id: \.element.id) { index, sample in
                sampleRow(
                    sample,
                    position: index + 1,
                    isDraggable: model.rankingMode == .personal
                )
            }
        }
    }

    private var libraryScope: Binding<AppModel.LibraryScope> {
        Binding(
            get: { model.libraryScope },
            set: { model.selectLibraryScope($0) }
        )
    }

    private var rankingMode: Binding<AppModel.RankingMode> {
        Binding(
            get: { model.rankingMode },
            set: { model.rankingMode = $0 }
        )
    }

    private func filterButton(_ title: String, environment: String?) -> some View {
        let isSelected = model.selectedEnvironment == environment
        return Button(title) {
            model.selectEnvironment(environment)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? Color.accentColor : Color.secondary)
        .controlSize(.small)
    }

    private func locallySortedSamples(in environment: String) -> [MicrophoneSample] {
        model.samples
            .filter { $0.environment == environment }
            .sorted {
                switch ($0.manualRank, $1.manualRank) {
                case let (left?, right?) where left != right: return left < right
                case (_?, nil): return true
                case (nil, _?): return false
                default:
                    if $0.measurements.score == $1.measurements.score {
                        return $0.createdAt > $1.createdAt
                    }
                    return $0.measurements.score > $1.measurements.score
                }
            }
    }

    private func sampleRow(
        _ sample: MicrophoneSample,
        position: Int,
        isDraggable: Bool
    ) -> some View {
        SampleRow(
            sample: sample,
            position: position,
            isDraggable: isDraggable,
            isConnected: isConnected(sample),
            isDefault: isDefault(sample),
            play: { model.play(sample) },
            use: { model.use(sample) },
            reorderBefore: { draggedID in
                model.reorderSample(draggedID: draggedID, before: sample.id)
            },
            updateEnvironment: { model.updateEnvironment(for: sample, to: $0) }
        )
    }

    private func isConnected(_ sample: MicrophoneSample) -> Bool {
        model.microphones.contains { $0.id == sample.microphoneID }
    }

    private func isDefault(_ sample: MicrophoneSample) -> Bool {
        model.microphones.first { $0.id == sample.microphoneID }?.deviceID == model.defaultInputID
    }
}

private struct SampleRow: View {
    let sample: MicrophoneSample
    let position: Int
    let isDraggable: Bool
    let isConnected: Bool
    let isDefault: Bool
    let play: () -> Void
    let use: () -> Void
    let reorderBefore: (UUID) -> Void
    let updateEnvironment: (String) -> Void

    @State private var isEditingEnvironment = false
    @State private var environmentDraft: String

    init(
        sample: MicrophoneSample,
        position: Int,
        isDraggable: Bool,
        isConnected: Bool,
        isDefault: Bool,
        play: @escaping () -> Void,
        use: @escaping () -> Void,
        reorderBefore: @escaping (UUID) -> Void,
        updateEnvironment: @escaping (String) -> Void
    ) {
        self.sample = sample
        self.position = position
        self.isDraggable = isDraggable
        self.isConnected = isConnected
        self.isDefault = isDefault
        self.play = play
        self.use = use
        self.reorderBefore = reorderBefore
        self.updateEnvironment = updateEnvironment
        _environmentDraft = State(initialValue: sample.environment)
    }

    private var scoreColor: Color {
        switch sample.measurements.score {
        case 80...: return .green
        case 60...: return .yellow
        default: return .red
        }
    }

    var body: some View {
        Group {
            if isDraggable {
                rowContent
                    .draggable(sample.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard
                            let value = items.first,
                            let draggedID = UUID(uuidString: value),
                            draggedID != sample.id
                        else { return false }
                        reorderBefore(draggedID)
                        return true
                    }
            } else {
                rowContent
            }
        }
        .alert("Edit environment", isPresented: $isEditingEnvironment) {
            TextField("Environment", text: $environmentDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                updateEnvironment(environmentDraft)
            }
        } message: {
            Text("This moves the sample into the renamed environment.")
        }
    }

    private var rowContent: some View {
        HStack(spacing: 14) {
            if isDraggable {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .frame(width: 18)
                    .accessibilityLabel("Drag to reorder")
            }

            ZStack {
                Circle()
                    .fill(scoreColor.opacity(0.16))
                Text("\(sample.measurements.score)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(scoreColor)
            }
            .frame(width: 48, height: 48)
            .accessibilityLabel("Quality score \(sample.measurements.score)")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text("\(position). \(sample.microphoneName)")
                        .font(.headline)
                    if isDefault {
                        Text("In use")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    } else if !isConnected {
                        Text("Disconnected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 5) {
                    Text(sample.environment)
                    Button {
                        environmentDraft = sample.environment
                        isEditingEnvironment = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit environment")
                    Text("·")
                    Text(sample.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text("\(sample.measurements.summary) · SNR \(sample.measurements.signalToNoiseDB, format: .number.precision(.fractionLength(0))) dB")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Button(action: play) {
                Label("Play", systemImage: "play.fill")
            }

            Button(isDefault ? "In Use" : "Use") {
                use()
            }
            .buttonStyle(.borderedProminent)
            .disabled(isDefault || !isConnected)
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}
