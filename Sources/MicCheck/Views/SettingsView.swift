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
                scoringSection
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
                .frame(minHeight: 86)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.separator.opacity(0.45), lineWidth: 1)
                }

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
                Text("A transparent, local 0–100 heuristic. No recording is uploaded or sent to an AI service.")
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(scoringConfiguration.components.enumerated()), id: \.element.id) { index, component in
                    HStack(alignment: .top, spacing: 14) {
                        Text(component.weight, format: .percent.precision(.fractionLength(0)))
                            .font(.headline.monospacedDigit())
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
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            Text("Signal extraction and scoring policy are separate modules, so weights and thresholds can be tested or revised without touching recording code.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Text("Current calibration: useful SNR starts at 6 dB and reaches full credit at 30 dB; voice level is rewarded from −30 to −12 dBFS; clipping risk is flagged above −8 dBFS or 0.1% clipped samples.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
