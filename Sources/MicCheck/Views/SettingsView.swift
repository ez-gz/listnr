import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var phraseDraft: String

    private let scoringConfiguration = AudioQualityScorer.Configuration.voiceComparison

    init(model: AppModel) {
        self.model = model
        _phraseDraft = State(initialValue: model.recordingPhrase)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                phraseSection
                Divider()
                Toggle("Beta — automatic quality scoring", isOn: Binding(
                    get: { model.betaScoring }, set: { model.betaScoring = $0 }
                ))
                .toggleStyle(.checkbox)
                if model.betaScoring { scoringSection }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var phraseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recording phrase")
                    .font(.title3.weight(.semibold))
                Text("Use the same phrase across microphones so comparisons remain meaningful.")
                    .foregroundStyle(.secondary)
            }

            TextEditor(text: $phraseDraft)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 86, maxHeight: 220)
                .fixedSize(horizontal: false, vertical: false)
                .cardStyle(cornerRadius: Theme.controlCornerRadius, fillOpacity: 0.5)

            HStack {
                Button("Reset to Default") {
                    model.resetRecordingPhrase()
                    phraseDraft = model.recordingPhrase
                }
                Spacer()
                Button("Save Phrase") {
                    model.updateRecordingPhrase(phraseDraft)
                    phraseDraft = model.recordingPhrase
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    phraseDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || phraseDraft.trimmingCharacters(in: .whitespacesAndNewlines) == model.recordingPhrase
                )
            }
        }
    }

    private var scoringSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Quality score")
                    .font(.title3.weight(.semibold))
                Text("0–100, computed on-device from the five measurements below. No model, no upload.")
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(scoringConfiguration.components.enumerated()), id: \.element.id) { index, component in
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(Int((component.weight * 100).rounded()))")
                                .font(.headline.monospacedDigit())
                            Text("pts")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(.tint)
                        .frame(width: 52, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(component.name)
                                .font(.headline)
                            Text(component.explanation)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 11)

                    if index < scoringConfiguration.components.count - 1 {
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 14)
            .cardStyle(cornerRadius: Theme.rowCornerRadius, fillOpacity: 0.35)
        }
    }
}
