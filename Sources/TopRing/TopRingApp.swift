import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // URLs that launch the app arrive before SwiftUI's scene is up.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets `swift run` show a regular app with a Dock icon and menu bar.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.shutdown() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: s) else { return }
        MainActor.assumeIsolated { AppModel.shared.handle(url) }
    }
}

@main
struct TopRingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("TopRing", id: "main") {
            LiveView(model: model, session: model.session)
                .background(WindowAccessor { model.window = $0 })
                .ignoresSafeArea()
        }
        .windowStyle(.hiddenTitleBar)
        .windowLevel(.floating)
        .defaultSize(width: 640, height: 360)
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
                Button("Mute / Unmute") { model.session.muted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Hide and Stop") { model.hideWindow() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}

/// Hands the hosting NSWindow to the model and sets it up as an always-on-top
/// viewer: floats on every Space and over full-screen apps, drags by its body.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Closing the video window ends the connection and quits, even when the
    /// Settings window is still open.
    final class Coordinator {
        private var token: NSObjectProtocol?

        func watch(_ window: NSWindow) {
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated { AppModel.shared.shutdown() }
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }

        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let w = view.window else { return }
            w.level = .floating
            w.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
            w.isMovableByWindowBackground = true
            w.titlebarAppearsTransparent = true
            context.coordinator.watch(w)
            onWindow(w)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
