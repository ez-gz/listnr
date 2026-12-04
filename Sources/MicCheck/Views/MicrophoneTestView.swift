import SwiftUI

struct MicrophoneTestView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 26) {
            Spacer()

            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, isActive: model.isRecording)

            VStack(spacing: 7) {
                Text(model.selectedMicrophone?.name ?? "Microphone")
                    .font(.title.weight(.semibold))
                Text(model.environmentText)
                    .foregroundStyle(.secondary)
            }

            if let startedAt = model.recordingStartedAt {
                RecordingProgressView(startedAt: startedAt, scoring: model.betaScoring)
            }

            ScrollView {
                Text("“\(model.recordingPhrase)”")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(18)
            }
            .frame(maxWidth: 560, minHeight: 90, maxHeight: 220)
            .fixedSize(horizontal: false, vertical: false)
            .cardStyle(cornerRadius: Theme.rowCornerRadius, fillOpacity: 0.55)

            if model.isRecording {
                RecordingControls(model: model)
            }

            Text("Recordings stay on this Mac.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding(24)
    }
}

private struct RecordingControls: View {
    let model: AppModel

    private var isBusy: Bool {
        model.isFinishingRecording || model.isCancellingRecording
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.cancelRecording()
            } label: {
                Text(model.isCancellingRecording ? "Canceling…" : "Cancel")
                    .frame(minWidth: 80)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isBusy)
            .keyboardShortcut(.escape, modifiers: [])

            Button {
                model.endRecording()
            } label: {
                Label(
                    model.isFinishingRecording ? "Finishing…" : "End Recording",
                    systemImage: "stop.fill"
                )
                .frame(minWidth: 120)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.red)
            .disabled(isBusy)
        }
    }
}

private struct RecordingProgressView: View {
    let startedAt: Date
    let scoring: Bool

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 0.1)) { context in
            let elapsed = min(AppModel.recordingDuration, context.date.timeIntervalSince(startedAt))
            let progress = elapsed / AppModel.recordingDuration
            VStack(spacing: 10) {
                Text(scoring && elapsed < RecordingAnalyzer.quietDuration ? "Stay quiet…" : "Speak now")
                    .font(.headline)
                    .foregroundStyle(scoring && elapsed < RecordingAnalyzer.quietDuration ? .secondary : .primary)
                ProgressView(value: progress)
                    .frame(width: 300)
                Text("\(Int(ceil(AppModel.recordingDuration - elapsed))) seconds")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
