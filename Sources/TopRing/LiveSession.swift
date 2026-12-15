import Foundation
import WebRTC

/// Forwards frames to the on-screen view and records when the last one came,
/// so the watchdog can tell a frozen stream from a live one. Called on
/// WebRTC's decode thread.
final class FrameRenderer: NSObject, RTCVideoRenderer, @unchecked Sendable {
    private let lock = NSLock()
    private var _lastFrame = Date.distantPast
    private weak var _target: RTCVideoRenderer?
    var onSize: ((CGSize) -> Void)?

    var target: RTCVideoRenderer? {
        get { lock.withLock { _target } }
        set { lock.withLock { _target = newValue } }
    }

    var lastFrame: Date { lock.withLock { _lastFrame } }

    func setSize(_ size: CGSize) {
        target?.setSize(size)
        let cb = onSize
        DispatchQueue.main.async { cb?(size) }
    }

    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame else { return }
        lock.withLock { _lastFrame = Date() }
        target?.renderFrame(frame)
    }
}

/// One continuous live view of a camera through Home Assistant's WebRTC
/// signaling (`camera/webrtc/offer`), the same path the HA frontend uses for
/// Ring. Ring ends live sessions after a few minutes and drops them on network
/// hiccups, so a watchdog rebuilds the session whenever it fails, stalls or
/// times out. The last frame stays on screen meanwhile.
@MainActor
final class LiveSession: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle
        case connecting
        case live
        case reconnecting(String)
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "Idle"
            case .connecting: return "Connecting…"
            case .live: return "LIVE"
            case .reconnecting(let why): return "Reconnecting (\(why))…"
            case .failed(let why): return why
            }
        }
    }

    @Published private(set) var status: Status = .idle {
        didSet {
            if status != oldValue { log("\(entityID ?? "-"): \(status.label)") }
            if (status == .idle) != (oldValue == .idle) { onActiveChange?() }
        }
    }
    @Published private(set) var videoSize = CGSize(width: 16, height: 9)
    @Published private(set) var reconnects = 0
    @Published var muted = false { didSet { applyMute() } }

    /// Called when streaming starts or stops, not on reconnects.
    var onActiveChange: (() -> Void)?
    let renderer = FrameRenderer()
    private(set) var entityID: String?
    var client: HAClient?

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
    }()

    private var pc: RTCPeerConnection?
    private var videoTrack: RTCVideoTrack?
    private var audioTrack: RTCAudioTrack?
    private var dataChannel: RTCDataChannel?
    private var subscriptionID: Int?
    private var sessionID: String?
    private var queuedCandidates: [RTCIceCandidate] = []
    private var generation = 0
    private var attempt = 0
    private var startedAt = Date()
    private var disconnectedSince: Date?
    private var watchdog: Timer?
    private var frameLogCounter = 0

    // Watchdog limits, seconds.
    private let connectTimeout: TimeInterval = 25
    private let stallTimeout: TimeInterval = 8
    private let firstFrameTimeout: TimeInterval = 12
    private var liveSince = Date()
    private let disconnectGrace: TimeInterval = 4

    override init() {
        super.init()
        renderer.onSize = { [weak self] size in
            MainActor.assumeIsolated {
                if size.width > 0, size.height > 0 { self?.videoSize = size }
            }
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Public

    func show(_ entityID: String?) {
        guard entityID != self.entityID else { return }
        self.entityID = entityID
        attempt = 0
        reconnects = 0
        start()
    }

    /// Fresh session now, e.g. from ⌘R or after the websocket came back.
    func reconnect() {
        attempt = 0
        start()
    }

    func stop() {
        generation += 1
        teardown()
        status = .idle
    }

    // MARK: Session lifecycle

    private func start() {
        generation += 1
        let gen = generation
        teardown()
        guard let entityID else { status = .idle; return }
        startedAt = Date()
        disconnectedSince = nil
        if attempt == 0 { status = .connecting }

        guard let client, client.state == .ready else {
            // The websocket is (re)connecting; AppModel calls reconnect() when ready.
            return
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let raw = try await client.call("camera/webrtc/get_client_config", ["entity_id": entityID])
                guard gen == self.generation else { return }
                let cfg = raw as? [String: Any] ?? [:]
                let pc = try self.makePeerConnection(cfg)
                let offer = try await self.createOffer(pc)
                guard gen == self.generation else { return }
                try await self.setLocal(pc, offer)
                if cfg["getCandidatesUpfront"] as? Bool == true {
                    await self.waitForGathering(pc, timeout: 3)
                }
                guard gen == self.generation, let sdp = pc.localDescription?.sdp else { return }
                self.subscriptionID = client.subscribe(
                    "camera/webrtc/offer",
                    ["entity_id": entityID, "offer": sdp]
                ) { [weak self] event in
                    self?.onSignal(event, gen: gen)
                }
            } catch {
                guard gen == self.generation else { return }
                self.retry(error.localizedDescription)
            }
        }
    }

    private func makePeerConnection(_ cfg: [String: Any]) throws -> RTCPeerConnection {
        let rtc = RTCConfiguration()
        rtc.sdpSemantics = .unifiedPlan
        rtc.continualGatheringPolicy = .gatherContinually
        let conf = cfg["configuration"] as? [String: Any] ?? [:]
        rtc.iceServers = (conf["iceServers"] as? [[String: Any]] ?? []).compactMap { s in
            let urls = (s["urls"] as? [String]) ?? (s["urls"] as? String).map { [$0] } ?? []
            guard !urls.isEmpty else { return nil }
            return RTCIceServer(urlStrings: urls,
                                username: s["username"] as? String,
                                credential: s["credential"] as? String)
        }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: rtc, constraints: constraints, delegate: self) else {
            throw HAClient.HAError(message: "could not create peer connection")
        }

        if let label = cfg["dataChannel"] as? String {
            dataChannel = pc.dataChannel(forLabel: label, configuration: RTCDataChannelConfiguration())
        }

        let recvOnly = RTCRtpTransceiverInit()
        recvOnly.direction = .recvOnly
        let audio = pc.addTransceiver(of: .audio, init: recvOnly)
        let video = pc.addTransceiver(of: .video, init: recvOnly)

        audioTrack = audio?.receiver.track as? RTCAudioTrack
        videoTrack = video?.receiver.track as? RTCVideoTrack
        videoTrack?.add(renderer)
        applyMute()

        self.pc = pc
        return pc
    }

    private func onSignal(_ event: [String: Any], gen: Int) {
        guard gen == generation, let pc else { return }
        switch event["type"] as? String {
        case "session":
            sessionID = event["session_id"] as? String
            let queued = queuedCandidates
            queuedCandidates.removeAll()
            queued.forEach(sendCandidate)
        case "answer":
            guard let sdp = event["answer"] as? String else { return }
            pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { [weak self] err in
                guard let err else { return }
                Task { @MainActor in
                    guard let self, gen == self.generation else { return }
                    self.retry("answer: \(err.localizedDescription)")
                }
            }
        case "candidate":
            let c = event["candidate"]
            let cand: RTCIceCandidate?
            if let d = c as? [String: Any], let s = d["candidate"] as? String {
                cand = RTCIceCandidate(sdp: s,
                                       sdpMLineIndex: Int32(d["sdpMLineIndex"] as? Int ?? 0),
                                       sdpMid: d["sdpMid"] as? String)
            } else if let s = c as? String {
                cand = RTCIceCandidate(sdp: s, sdpMLineIndex: 0, sdpMid: "0")
            } else {
                cand = nil
            }
            if let cand, !cand.sdp.isEmpty { pc.add(cand) { _ in } }
        case "error":
            retry(event["message"] as? String ?? "camera error")
        default:
            break
        }
    }

    private func sendCandidate(_ c: RTCIceCandidate) {
        guard let client, let sessionID, let entityID else { return }
        client.send([
            "type": "camera/webrtc/candidate",
            "entity_id": entityID,
            "session_id": sessionID,
            "candidate": [
                "candidate": c.sdp,
                "sdpMid": c.sdpMid ?? "0",
                "sdpMLineIndex": Int(c.sdpMLineIndex),
            ] as [String: Any],
        ])
    }

    private func retry(_ reason: String) {
        attempt += 1
        reconnects += 1
        generation += 1
        let gen = generation
        teardown()
        status = .reconnecting(reason)
        let delay = min(15, 0.5 * pow(2, Double(attempt - 1)))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.start()
        }
    }

    private func teardown() {
        if let id = subscriptionID { client?.unsubscribe(id) }
        subscriptionID = nil
        sessionID = nil
        queuedCandidates.removeAll()
        videoTrack?.remove(renderer)
        videoTrack = nil
        audioTrack = nil
        dataChannel?.close()
        dataChannel = nil
        pc?.close()
        pc = nil
    }

    private func tick() {
        guard entityID != nil, pc != nil else { return }
        let now = Date()
        frameLogCounter += 1
        if status == .live, frameLogCounter % 30 == 0 {
            log("\(entityID ?? "-"): live, last frame \(String(format: "%.1f", now.timeIntervalSince(renderer.lastFrame)))s ago, \(Int(videoSize.width))x\(Int(videoSize.height))")
        }
        switch status {
        case .live:
            let lastFrame = renderer.lastFrame
            let gotFrame = lastFrame > liveSince
            let quiet = now.timeIntervalSince(gotFrame ? lastFrame : liveSince)
            if quiet > (gotFrame ? stallTimeout : firstFrameTimeout) {
                retry("stalled")
            } else if let since = disconnectedSince, now.timeIntervalSince(since) > disconnectGrace {
                retry("disconnected")
            }
        case .connecting, .reconnecting:
            if now.timeIntervalSince(startedAt) > connectTimeout { retry("timeout") }
        default:
            break
        }
    }

    private func becameLive() {
        disconnectedSince = nil
        guard status != .live else { return }
        attempt = 0
        liveSince = Date()
        status = .live
    }

    private func applyMute() {
        audioTrack?.isEnabled = !muted
    }

    // MARK: Async wrappers

    private func createOffer(_ pc: RTCPeerConnection) async throws -> RTCSessionDescription {
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { cont in
            pc.offer(for: constraints) { sdp, err in
                if let sdp { cont.resume(returning: sdp) }
                else { cont.resume(throwing: err ?? HAClient.HAError(message: "no offer")) }
            }
        }
    }

    private func setLocal(_ pc: RTCPeerConnection, _ sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(sdp) { err in
                if let err { cont.resume(throwing: err) } else { cont.resume() }
            }
        }
    }

    private func waitForGathering(_ pc: RTCPeerConnection, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while pc.iceGatheringState != .complete, Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }
}

// MARK: - RTCPeerConnectionDelegate (called on WebRTC's signaling thread)

extension LiveSession: RTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        let pcID = ObjectIdentifier(peerConnection)
        Task { @MainActor in
            guard let pc = self.pc, ObjectIdentifier(pc) == pcID else { return }
            switch newState {
            case .connected:
                self.becameLive()
            case .disconnected:
                if self.disconnectedSince == nil { self.disconnectedSince = Date() }
            case .failed, .closed:
                self.retry(newState == .failed ? "failed" : "closed")
            default:
                break
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        let pcID = ObjectIdentifier(peerConnection)
        Task { @MainActor in
            guard let pc = self.pc, ObjectIdentifier(pc) == pcID else { return }
            if self.sessionID == nil {
                self.queuedCandidates.append(candidate)
            } else {
                self.sendCandidate(candidate)
            }
        }
    }
}

func log(_ message: String) {
    let ts = ISO8601DateFormatter().string(from: Date())
    FileHandle.standardError.write(Data("[\(ts)] \(message)\n".utf8))
}
