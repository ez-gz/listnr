import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar first: no Dock icon or window until the library is opened.
        NSApp.setActivationPolicy(.accessory)
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.async {
                let hasAppWindow = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain && !($0 is NSPanel) }
                if !hasAppWindow { NSApp.setActivationPolicy(.accessory) }
            }
        }
    }
}

@main
struct MicCheckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model) { showLibrary() }
        } label: {
            Image(systemName: model.activeMicrophone?.symbol ?? "mic.slash")
        }
        .menuBarExtraStyle(.window)

        Window("MicCheck", id: "main") {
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
    }

    private func showLibrary() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
