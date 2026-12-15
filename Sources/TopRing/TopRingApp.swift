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
        AppModel.shared.showWindow()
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
        // The video window is a plain NSWindow (ViewerWindow): SwiftUI does not
        // open its own window scenes when a ringview:// URL launches the app.
        Settings {
            SettingsView().environmentObject(model)
        }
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
    }
}

/// The always-on-top video window: floats on every Space and over full-screen
/// apps, drags by its body. Closing it ends the connection and quits, even
/// when the Settings window is still open.
final class ViewerWindow: NSWindow, NSWindowDelegate {
    init(model: AppModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = "TopRing"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        isRestorable = false
        level = .floating
        collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
        let host = NSHostingView(rootView: LiveView(model: model, session: model.session).ignoresSafeArea())
        host.sizingOptions = [.minSize]
        contentView = host
        delegate = self
        center()
        setFrameAutosaveName("main")
    }

    func windowWillClose(_ notification: Notification) {
        AppModel.shared.shutdown()
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
