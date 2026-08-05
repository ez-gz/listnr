import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }
}

@main
struct MicCheckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("MicCheck", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 780, minHeight: 620)
        }
        .defaultSize(width: 920, height: 760)

        .commands {
            CommandGroup(after: .newItem) {
                Button("Refresh Microphones") {
                    model.refreshMicrophones()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }

        MenuBarExtra("MicCheck", systemImage: "waveform.badge.mic") {
            MicCheckMenu(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct MicCheckMenu: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel

    var body: some View {
        Button("Record a Sample…") {
            showMainWindow()
        }

        if let defaultMicrophone = model.microphones.first(where: { $0.deviceID == model.defaultInputID }) {
            Divider()
            Text("In use: \(defaultMicrophone.name)")
        }

        Divider()
        Button("Refresh Microphones") {
            model.refreshMicrophones()
        }
        Button("Quit MicCheck") {
            NSApp.terminate(nil)
        }
    }

    private func showMainWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            NSApp.windows.first(where: { $0.canBecomeKey })?.makeKeyAndOrderFront(nil)
        }
    }
}
