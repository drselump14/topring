import Foundation

/// Minimal Home Assistant websocket client: auth, request/result, subscriptions.
/// Everything runs on the main actor; socket callbacks hop back to it.
@MainActor
final class HAClient {
    enum State: Equatable { case disconnected, connecting, ready }

    struct HAError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private(set) var state: State = .disconnected
    var onReady: (() -> Void)?
    var onDisconnect: ((Error?) -> Void)?

    private let baseURL: URL
    private let token: String
    private var task: URLSessionWebSocketTask?
    private var nextID = 1
    private var pending: [Int: (Result<Any?, Error>) -> Void] = [:]
    private var subscriptions: [Int: ([String: Any]) -> Void] = [:]
    private var lastReceived = Date()
    private var heartbeat: Timer?

    init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }

    func connect() {
        guard state == .disconnected else { return }
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        comps.scheme = comps.scheme == "https" ? "wss" : "ws"
        comps.path = "/api/websocket"
        let t = URLSession.shared.webSocketTask(with: comps.url!)
        t.maximumMessageSize = 16 << 20
        task = t
        state = .connecting
        lastReceived = Date()
        t.resume()
        receive(on: t)

        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
    }

    func disconnect() {
        fail(nil, notify: false)
    }

    // MARK: Requests

    @discardableResult
    func send(_ message: [String: Any]) -> Int {
        let id = nextID
        nextID += 1
        var m = message
        m["id"] = id
        write(m)
        return id
    }

    func call(_ type: String, _ payload: [String: Any] = [:]) async throws -> Any? {
        guard state == .ready else { throw HAError(message: "not connected") }
        var m = payload
        m["type"] = type
        return try await withCheckedThrowingContinuation { cont in
            let id = send(m)
            pending[id] = { cont.resume(with: $0) }
        }
    }

    /// Starts a subscription. `handler` receives each `event` payload; a failed
    /// subscribe arrives as `["type": "error", "message": ...]`.
    func subscribe(_ type: String, _ payload: [String: Any], handler: @escaping ([String: Any]) -> Void) -> Int {
        var m = payload
        m["type"] = type
        let id = send(m)
        subscriptions[id] = handler
        pending[id] = { [weak self] result in
            if case .failure(let e) = result {
                self?.subscriptions[id] = nil
                handler(["type": "error", "message": e.localizedDescription])
            }
        }
        return id
    }

    func unsubscribe(_ id: Int) {
        guard subscriptions.removeValue(forKey: id) != nil, state == .ready else { return }
        send(["type": "unsubscribe_events", "subscription": id])
    }

    // MARK: Socket

    private func write(_ m: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: m),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { [weak self] err in
            guard let err else { return }
            Task { @MainActor in
                guard let self, self.task === task else { return }
                self.fail(err)
            }
        }
    }

    private func receive(on t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === t else { return }
                switch result {
                case .success(let msg):
                    self.lastReceived = Date()
                    switch msg {
                    case .string(let s): self.handle(Data(s.utf8))
                    case .data(let d): self.handle(d)
                    @unknown default: break
                    }
                    self.receive(on: t)
                case .failure(let e):
                    self.fail(e)
                }
            }
        }
    }

    private func handle(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return }
        // HA may coalesce messages into a JSON array.
        let messages = (obj as? [[String: Any]]) ?? [(obj as? [String: Any]) ?? [:]]
        for m in messages { dispatch(m) }
    }

    private func dispatch(_ m: [String: Any]) {
        switch m["type"] as? String {
        case "auth_required":
            write(["type": "auth", "access_token": token])
        case "auth_ok":
            state = .ready
            onReady?()
        case "auth_invalid":
            fail(HAError(message: "Home Assistant rejected the token: \(m["message"] as? String ?? "")"))
        case "result":
            guard let id = m["id"] as? Int, let cb = pending.removeValue(forKey: id) else { return }
            if m["success"] as? Bool == true {
                cb(.success(m["result"]))
            } else {
                let err = m["error"] as? [String: Any]
                cb(.failure(HAError(message: err?["message"] as? String ?? "request failed")))
            }
        case "event":
            guard let id = m["id"] as? Int, let ev = m["event"] as? [String: Any] else { return }
            subscriptions[id]?(ev)
        default:
            break // pong etc.
        }
    }

    private func beat() {
        guard state == .ready else { return }
        if Date().timeIntervalSince(lastReceived) > 50 {
            fail(HAError(message: "websocket heartbeat lost"))
            return
        }
        send(["type": "ping"])
    }

    private func fail(_ error: Error?, notify: Bool = true) {
        guard state != .disconnected else { return }
        heartbeat?.invalidate()
        heartbeat = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        state = .disconnected
        let cbs = pending.values
        pending.removeAll()
        subscriptions.removeAll()
        for cb in cbs { cb(.failure(error ?? HAError(message: "disconnected"))) }
        if notify { onDisconnect?(error) }
    }
}
