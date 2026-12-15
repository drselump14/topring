import AppKit
import Foundation

struct Camera: Identifiable, Hashable {
    let id: String   // entity_id
    let name: String
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var cameras: [Camera] = []
    @Published private(set) var connectionError: String?
    @Published var selected: String? {
        didSet {
            UserDefaults.standard.set(selected, forKey: "lastCamera")
            session.show(selected)
        }
    }

    let session = LiveSession()
    private var client: HAClient?
    private var wsAttempt = 0

    init() {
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
            self.session.reconnect()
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
            if selected == nil || !cams.contains(where: { $0.id == selected }) {
                let last = UserDefaults.standard.string(forKey: "lastCamera")
                selected = cams.first(where: { $0.id == last })?.id ?? cams.first?.id
            }
        } catch {
            connectionError = "Could not list cameras: \(error.localizedDescription)"
        }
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
