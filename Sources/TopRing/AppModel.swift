import AppKit
import Foundation

struct Camera: Identifiable, Hashable, Codable {
    let id: String   // entity_id
    let name: String
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var cameras: [Camera] = []
    @Published private(set) var connectionError: String?
    @Published var selected: String? {
        didSet {
            UserDefaults.standard.set(selected, forKey: "lastCamera")
            session.show(selected)
            writeCache()
        }
    }

    let session = LiveSession()
    private(set) var window: NSWindow?
    private var client: HAClient?
    private var wsAttempt = 0
    /// Set by hideWindow(), so a websocket reconnect does not resume streaming.
    private var stoppedByHide = false
    private var pendingCommands: [URL] = []

    init() {
        session.onActiveChange = { [weak self] in self?.writeCache() }
        // Also covers unhiding from the Dock or ⌘-Tab.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didUnhideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeIfStopped() }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartConnection() }
        }
        connect()
    }

    func restartConnection() {
        client?.disconnect()
        client = nil
        wsAttempt = 0
        connect()
    }

    /// Ends the Ring session and closes the Home Assistant socket for good.
    func shutdown() {
        guard let c = client else { return }
        session.stop()
        session.client = nil
        client = nil
        c.disconnect()
        log("connection closed")
    }

    private func connect() {
        guard let url = Config.baseURL else {
            connectionError = "Invalid Home Assistant URL — set it in Settings (⌘,)."
            return
        }
        let token: String
        do { token = try Config.token() } catch {
            connectionError = error.localizedDescription
            return
        }

        let c = HAClient(baseURL: url, token: token)
        c.onReady = { [weak self] in
            guard let self else { return }
            self.wsAttempt = 0
            self.connectionError = nil
            Task { await self.loadCameras() }
            if !self.stoppedByHide { self.session.reconnect() }
        }
        c.onDisconnect = { [weak self] err in
            guard let self, self.client === c else { return }
            self.connectionError = err?.localizedDescription ?? "Disconnected"
            self.wsAttempt += 1
            let delay = min(30, pow(2, Double(self.wsAttempt)))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.client === c else { return }
                c.connect()
            }
        }
        client = c
        session.client = c
        c.connect()
    }

    private func loadCameras() async {
        guard let client else { return }
        do {
            // Prefer the Ring integration's cameras; fall back to every camera.
            let registry = try await client.call("config/entity_registry/list") as? [[String: Any]] ?? []
            let ring = Set(registry.compactMap { e -> String? in
                guard e["platform"] as? String == "ring",
                      e["disabled_by"] is NSNull || e["disabled_by"] == nil,
                      let id = e["entity_id"] as? String, id.hasPrefix("camera.") else { return nil }
                return id
            })
            let states = try await client.call("get_states") as? [[String: Any]] ?? []
            var cams: [Camera] = states.compactMap { s in
                guard let id = s["entity_id"] as? String, id.hasPrefix("camera."),
                      ring.isEmpty || ring.contains(id) else { return nil }
                let attrs = s["attributes"] as? [String: Any]
                var name = attrs?["friendly_name"] as? String ?? id
                if name.hasSuffix(" Live view") { name.removeLast(" Live view".count) }
                return Camera(id: id, name: name)
            }
            cams.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            cameras = cams
            writeCache()
            if selected == nil || !cams.contains(where: { $0.id == selected }) {
                let last = UserDefaults.standard.string(forKey: "lastCamera")
                selected = cams.first(where: { $0.id == last })?.id ?? cams.first?.id
            }
            replayPending()
        } catch {
            connectionError = "Could not list cameras: \(error.localizedDescription)"
        }
    }

    // MARK: Remote control (ringview:// URLs, used by the Alfred workflow)

    /// ringview://show[/<camera>]   show the window (and switch camera)
    /// ringview://camera/<camera>   switch camera (entity_id or name)
    /// ringview://hide              hide and stop streaming
    /// ringview://toggle            show / hide
    /// ringview://next | prev | mute | reconnect | quit
    func handle(_ url: URL) {
        guard url.scheme == "ringview" else { return }
        let command = (url.host ?? "").lowercased()
        let arg = url.pathComponents.dropFirst().joined(separator: "/").removingPercentEncoding ?? ""

        // Camera names are not known until HA answers; replay afterwards.
        if (command == "camera" || (command == "show" && !arg.isEmpty)) && cameras.isEmpty {
            pendingCommands.append(url)
            if command == "show" { showWindow() }
            return
        }

        switch command {
        case "show":
            if !arg.isEmpty { selectCamera(matching: arg) }
            showWindow()
        case "camera":
            selectCamera(matching: arg)
            showWindow()
        case "hide":
            hideWindow()
        case "toggle":
            if window?.isVisible == true && !NSApp.isHidden { hideWindow() } else { showWindow() }
        case "next": step(1); showWindow()
        case "prev", "previous": step(-1); showWindow()
        case "mute": session.muted.toggle()
        case "reconnect": session.reconnect(); showWindow()
        case "quit": NSApp.terminate(nil)
        default: log("unknown command: \(url.absoluteString)")
        }
    }

    func selectCamera(matching query: String) {
        let q = query.lowercased()
        let match = cameras.first { $0.id.lowercased() == q }
            ?? cameras.first { $0.name.lowercased() == q }
            ?? cameras.first { $0.name.lowercased().hasPrefix(q) }
            ?? cameras.first { $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q) }
        if let match { selected = match.id } else { log("no camera matches \"\(query)\"") }
    }

    func showWindow() {
        let w = window ?? ViewerWindow(model: self)
        window = w
        NSApp.unhide(nil)
        w.orderFrontRegardless()
        resumeIfStopped()
    }

    private func resumeIfStopped() {
        stoppedByHide = false
        if session.status == .idle, selected != nil, client != nil { session.reconnect() }
    }

    /// Hiding also stops the stream, so the camera is not kept awake.
    func hideWindow() {
        // "Hide" launched the app: there is nothing to hide, so do not stay open.
        guard window != nil else { NSApp.terminate(nil); return }
        stoppedByHide = true
        session.stop()
        NSApp.hide(nil)
    }

    /// Camera list for the Alfred workflow, so it can list cameras without HA.
    private func writeCache() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TopRing", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // `showing` is the camera streaming now, not the last one picked. The
        // pid lets the workflow ignore it if the app died without cleaning up.
        struct Cache: Codable { let cameras: [Camera]; let showing: String?; let pid: Int32 }
        let showing = session.status == .idle ? nil : selected
        if let data = try? JSONEncoder().encode(Cache(cameras: cameras, showing: showing, pid: getpid())) {
            try? data.write(to: dir.appendingPathComponent("cameras.json"), options: .atomic)
        }
    }

    private func replayPending() {
        let urls = pendingCommands
        pendingCommands.removeAll()
        urls.forEach(handle)
    }

    func select(index: Int) {
        guard cameras.indices.contains(index) else { return }
        selected = cameras[index].id
    }

    func step(_ delta: Int) {
        guard !cameras.isEmpty else { return }
        let i = cameras.firstIndex(where: { $0.id == selected }) ?? 0
        select(index: (i + delta + cameras.count) % cameras.count)
    }
}
