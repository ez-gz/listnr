import SwiftUI

/// The popover that drops from the menu bar: pick a mic, pick its direction, set auto-switch.
struct MenuBarView: View {
    let model: AppModel
    let openLibrary: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Picker("Location", selection: Binding(
                get: { model.currentLocation },
                set: { model.setLocation($0) }
            )) {
                Text("Global").tag(String?.none)
                ForEach(model.availableEnvironments, id: \.self) { location in
                    Text(location).tag(Optional(location))
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            Divider().padding(.horizontal, 12)

            if model.microphones.isEmpty {
                Text("No microphones connected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 2) {
                    ForEach(model.orderedMicrophones) { mic in
                        MicRow(model: model, mic: mic)
                    }
                }
                .padding(6)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            Divider().padding(.horizontal, 12)
            footer
        }
        .frame(width: 320)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 34, height: 34)
                Image(systemName: model.activeMicrophone?.symbol ?? "mic.slash")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(model.activeMicrophone?.name ?? "No microphone")
                    .font(.system(.subheadline, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.autoSwitch ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 6, height: 6)
                    Text(model.autoSwitch ? "Auto-switching" : "Manual")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Auto", isOn: Binding(get: { model.autoSwitch }, set: { model.autoSwitch = $0 }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Automatically use the highest-priority connected microphone when devices change")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .animation(.easeInOut(duration: 0.2), value: model.activeMicrophone?.id)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button(action: openLibrary) {
                Label("Test & Compare", systemImage: "waveform")
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .foregroundStyle(.secondary)
    }
}

private struct MicRow: View {
    let model: AppModel
    let mic: Microphone
    @State private var hovering = false

    private var isActive: Bool { mic.deviceID == model.defaultInputID }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: mic.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isActive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                    )
                    .foregroundStyle(isActive ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(mic.name)
                        .font(.callout.weight(isActive ? .semibold : .regular))
                        .lineLimit(1)
                    if let current = mic.sources.first(where: { $0.id == mic.currentSourceID }) {
                        Text(current.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                if hovering {
                    HStack(spacing: 0) {
                        reorderButton("chevron.up", delta: -1)
                        reorderButton("chevron.down", delta: 1)
                    }
                    .transition(.opacity)
                }
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }

            if isActive, mic.sources.count > 1 {
                Picker("Direction", selection: Binding(
                    get: { mic.currentSourceID ?? mic.sources[0].id },
                    set: { id in
                        if let source = mic.sources.first(where: { $0.id == id }) {
                            model.setSource(source, for: mic)
                        }
                    }
                )) {
                    ForEach(mic.sources) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .padding(.leading, 36)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.12) : (hovering ? Color.primary.opacity(0.06) : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture { model.activate(mic) }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.spring(duration: 0.25), value: isActive)
    }

    private func reorderButton(_ symbol: String, delta: Int) -> some View {
        Button { model.movePriority(mic, by: delta) } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(delta < 0 ? "Raise priority" : "Lower priority")
    }
}
