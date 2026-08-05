import SwiftUI

struct ContentView: View {
    let model: AppModel
    @State private var selectedTab = AppTab.library

    private enum AppTab: Hashable {
        case library
        case settings
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            Group {
                switch model.screen {
                case .library:
                    TabView(selection: $selectedTab) {
                        ScrollView {
                            VStack(spacing: 22) {
                                QuickRecordView(model: model)
                                SampleLibraryView(model: model)
                            }
                            .padding(24)
                        }
                        .tabItem { Label("Library", systemImage: "waveform") }
                        .tag(AppTab.library)

                        SettingsView(model: model)
                            .tabItem { Label("Settings", systemImage: "gearshape") }
                            .tag(AppTab.settings)
                    }
                case .recording:
                    MicrophoneTestView(model: model)
                }
            }

            if let error = model.errorMessage {
                messageBar(error, color: .red, icon: "exclamationmark.triangle.fill")
            } else if let status = model.statusMessage {
                messageBar(status, color: .green, icon: "checkmark.circle.fill")
            }
        }
        .background(.background)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("MicCheck")
                    .font(.title2.weight(.semibold))
                Text("Know which microphone wins in this room.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Local only")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.quaternary, in: Capsule())
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func messageBar(_ text: String, color: Color, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.callout)
            Spacer()
            Button {
                model.dismissMessage()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 11)
        .background(color.opacity(0.08))
    }
}
