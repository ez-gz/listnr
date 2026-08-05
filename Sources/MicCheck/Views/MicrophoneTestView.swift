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
                RecordingProgressView(startedAt: startedAt)
            }

            Text("“\(model.recordingPhrase)”")
                .font(.title3)
                .multilineTextAlignment(.center)
                .padding(18)
                .frame(maxWidth: 560)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))

            if let startedAt = model.recordingStartedAt {
                EndRecordingButton(model: model, startedAt: startedAt)
            }

            Text("The recording and measurements stay on this Mac.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding(24)
    }
}

private struct EndRecordingButton: View {
    let model: AppModel
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 0.1)) { context in
            let elapsed = context.date.timeIntervalSince(startedAt)
            let hasEnoughAudio = elapsed >= AppModel.minimumRecordingDuration

            VStack(spacing: 7) {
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
                .disabled(!hasEnoughAudio || model.isFinishingRecording)
                .keyboardShortcut(.escape, modifiers: [])

                if !hasEnoughAudio {
                    Text("Available after the two-second room-tone check")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

private struct RecordingProgressView: View {
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 0.1)) { context in
            let elapsed = min(AppModel.recordingDuration, context.date.timeIntervalSince(startedAt))
            let progress = elapsed / AppModel.recordingDuration
            VStack(spacing: 10) {
                Text(elapsed < RecordingAnalyzer.quietDuration ? "Stay quiet…" : "Speak now")
                    .font(.headline)
                    .foregroundStyle(elapsed < RecordingAnalyzer.quietDuration ? .secondary : .primary)
                ProgressView(value: progress)
                    .frame(width: 300)
                Text("\(Int(ceil(AppModel.recordingDuration - elapsed))) seconds")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
