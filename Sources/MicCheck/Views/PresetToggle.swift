import SwiftUI

struct PresetToggle: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Label("Quiet", systemImage: "speaker.wave.1")
                .foregroundStyle(model.currentLocation == .quiet ? .primary : .secondary)
            Toggle("Loud environment", isOn: Binding(
                get: { model.currentLocation == .loud },
                set: { model.setLocation($0 ? .loud : .quiet) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .accessibilityValue(model.currentLocation.title)
            Label("Loud", systemImage: "speaker.wave.3")
                .foregroundStyle(model.currentLocation == .loud ? .primary : .secondary)
        }
        .font(.callout.weight(.medium))
        .help("Switch between your quiet and loud microphone priorities")
    }
}
