import SwiftUI

struct SampleLibraryView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your microphone library")
                        .font(.title3.weight(.semibold))
                    Text("Listen to your recordings and drag rows into your preferred order.")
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

            if model.betaScoring && canChooseRanking {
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
            } else if model.displayedGroups.isEmpty {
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
                let groups = sortedGroups(in: environment)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(environment)
                            .font(.headline)
                        Text("\(groups.count)")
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
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        sampleRow(group, position: index + 1, isDraggable: false)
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

            ForEach(Array(model.displayedGroups.enumerated()), id: \.element.id) { index, group in
                sampleRow(
                    group,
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

    /// Mirrors the grouped-overview's own manual-rank-else-score ordering, independent of
    /// the ranked-library's global ranking-mode toggle.
    private func sortedGroups(in environment: String) -> [SampleGroup] {
        SampleGroup.grouping(model.samples.filter { $0.environment == environment })
            .sorted {
                switch ($0.current.manualRank, $1.current.manualRank) {
                case let (left?, right?) where left != right: return left < right
                case (_?, nil): return true
                case (nil, _?): return false
                default:
                    if !model.betaScoring || $0.current.measurements.score == $1.current.measurements.score {
                        return $0.current.createdAt > $1.current.createdAt
                    }
                    return $0.current.measurements.score > $1.current.measurements.score
                }
            }
    }

    private func sampleRow(
        _ group: SampleGroup,
        position: Int,
        isDraggable: Bool
    ) -> some View {
        SampleRow(
            current: group.current,
            history: group.history,
            position: position,
            isDraggable: isDraggable,
            showScore: model.betaScoring,
            isConnected: isConnected(group.current),
            isDefault: isDefault(group.current),
            isPlaying: { model.playingSampleID == $0.id },
            play: { model.play($0) },
            use: { model.use(group.current) },
            delete: { model.delete($0) },
            reorderBefore: { draggedID in
                model.reorderSample(draggedID: draggedID, before: group.current.id)
            },
            updateEnvironment: { model.updateEnvironment(for: group.current, to: $0) }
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
    let current: MicrophoneSample
    let history: [MicrophoneSample]
    let position: Int
    let isDraggable: Bool
    let showScore: Bool
    let isConnected: Bool
    let isDefault: Bool
    let isPlaying: (MicrophoneSample) -> Bool
    let play: (MicrophoneSample) -> Void
    let use: () -> Void
    let delete: (MicrophoneSample) -> Void
    let reorderBefore: (UUID) -> Void
    let updateEnvironment: (String) -> Void

    @State private var isEditingEnvironment = false
    @State private var environmentDraft: String
    @State private var isHovering = false
    @State private var isConfirmingDelete = false

    init(
        current: MicrophoneSample,
        history: [MicrophoneSample],
        position: Int,
        isDraggable: Bool,
        showScore: Bool,
        isConnected: Bool,
        isDefault: Bool,
        isPlaying: @escaping (MicrophoneSample) -> Bool,
        play: @escaping (MicrophoneSample) -> Void,
        use: @escaping () -> Void,
        delete: @escaping (MicrophoneSample) -> Void,
        reorderBefore: @escaping (UUID) -> Void,
        updateEnvironment: @escaping (String) -> Void
    ) {
        self.current = current
        self.history = history
        self.position = position
        self.isDraggable = isDraggable
        self.showScore = showScore
        self.isConnected = isConnected
        self.isDefault = isDefault
        self.isPlaying = isPlaying
        self.play = play
        self.use = use
        self.delete = delete
        self.reorderBefore = reorderBefore
        self.updateEnvironment = updateEnvironment
        _environmentDraft = State(initialValue: current.environment)
    }

    private var scoreColor: Color {
        switch current.measurements.score {
        case 80...: return .green
        case 60...: return .yellow
        default: return .red
        }
    }

    var body: some View {
        Group {
            if isDraggable {
                rowContent
                    .draggable(current.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard
                            let value = items.first,
                            let draggedID = UUID(uuidString: value),
                            draggedID != current.id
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
        .confirmationDialog(
            "Delete this recording?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                delete(current)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the recording file. This can't be undone.")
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

            if showScore && current.measurements.isScored != false {
                ZStack {
                    Circle()
                        .stroke(scoreColor.opacity(0.18), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: CGFloat(current.measurements.score) / 100)
                        .stroke(scoreColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(current.measurements.score)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(scoreColor)
                }
                .frame(width: 48, height: 48)
                .accessibilityLabel("Quality score \(current.measurements.score)")
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text("\(position). \(current.microphoneName)")
                        .font(.headline)
                    if isDefault {
                        StatusPill(text: "In use", color: .green)
                    } else if !isConnected {
                        StatusPill(text: "Disconnected", color: .secondary)
                    }
                }
                HStack(spacing: 5) {
                    Text(current.environment)
                    Button {
                        environmentDraft = current.environment
                        isEditingEnvironment = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit environment")
                    Text("·")
                    Text(current.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    if !history.isEmpty {
                        Text("·")
                        versionMenu
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if showScore && current.measurements.isScored != false {
                    Text("\(current.measurements.summary) · SNR \(current.measurements.signalToNoiseDB, format: .number.precision(.fractionLength(0))) dB")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 8)

            Button(action: { play(current) }) {
                Label(isPlaying(current) ? "Stop" : "Play", systemImage: isPlaying(current) ? "stop.fill" : "play.fill")
            }

            Button(isDefault ? "In Use" : "Use") {
                use()
            }
            .buttonStyle(.borderedProminent)
            .disabled(isDefault || !isConnected)

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete recording")
        }
        .padding(14)
        .cardStyle(cornerRadius: Theme.rowCornerRadius, fillOpacity: isHovering ? 0.55 : 0.4)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    private var versionMenu: some View {
        Menu {
            ForEach(history) { version in
                Menu {
                    Button {
                        play(version)
                    } label: {
                        Label(isPlaying(version) ? "Stop" : "Play", systemImage: isPlaying(version) ? "stop.fill" : "play.fill")
                    }
                    Button(role: .destructive) {
                        delete(version)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Text(version.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    if showScore && version.measurements.isScored != false {
                        Text("Score \(version.measurements.score)")
                    }
                }
            }
        } label: {
            Label("\(history.count) older \(history.count == 1 ? "version" : "versions")", systemImage: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
