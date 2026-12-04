import SwiftUI

struct QuickRecordView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Record a sample")
                        .font(.title3.weight(.semibold))
                    Text(model.betaScoring ? "Nine seconds, with two quiet seconds before speaking." : "Record up to nine seconds, then listen and set your priorities.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.refreshMicrophones()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }

            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Microphone")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker("Microphone", selection: microphoneSelection) {
                        if model.microphones.isEmpty {
                            Text("No microphones found").tag(String?.none)
                        }
                        ForEach(model.microphones) { microphone in
                            HStack {
                                Text(microphone.name)
                                if model.defaultInputID == microphone.deviceID {
                                    Text("— current")
                                }
                            }
                            .tag(Optional(microphone.id))
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 250)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Preset")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    PresetToggle(model: model)
                        .frame(minWidth: 230, minHeight: 24)
                }

                Button(action: record) {
                    Label("Record", systemImage: "record.circle")
                        .frame(minWidth: 72)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canRecord)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding(18)
        .cardStyle()
    }

    private var microphoneSelection: Binding<String?> {
        Binding(
            get: { model.selectedMicrophoneID },
            set: { model.selectedMicrophoneID = $0 }
        )
    }

    private func record() {
        guard model.canRecord else { return }
        model.startRecording()
    }
}
