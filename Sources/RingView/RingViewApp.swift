import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets `swift run` show a regular app with a Dock icon and menu bar.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct RingViewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage("floatOnTop") private var floatOnTop = false

    var body: some Scene {
        WindowGroup("Ring") {
            ContentView()
                .environmentObject(model)
                .onAppear { applyFloat() }
                .onChange(of: floatOnTop) { applyFloat() }
        }
        .defaultSize(width: 1100, height: 650)
        .commands {
            CommandMenu("Camera") {
                ForEach(Array(model.cameras.prefix(9).enumerated()), id: \.element.id) { i, cam in
                    Button(cam.name) { model.select(index: i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
                Button("Next Camera") { model.step(1) }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Previous Camera") { model.step(-1) }
                    .keyboardShortcut("[", modifiers: .command)
                Divider()
                Button("Reconnect") { model.session.reconnect() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(model.session.muted ? "Unmute" : "Mute") { model.session.muted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Toggle("Float on Top", isOn: $floatOnTop)
                    .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView().environmentObject(model)
        }
    }

    private func applyFloat() {
        DispatchQueue.main.async {
            for w in NSApp.windows where w.isVisible && !(w.identifier?.rawValue.contains("Settings") ?? false) {
                w.level = floatOnTop ? .floating : .normal
            }
        }
    }
}
