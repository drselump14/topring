import SwiftUI
import WebRTC

struct VideoView: NSViewRepresentable {
    let renderer: FrameRenderer

    func makeNSView(context: Context) -> RTCMTLNSVideoView {
        let view = RTCMTLNSVideoView(frame: .zero)
        renderer.target = view
        return view
    }

    func updateNSView(_ view: RTCMTLNSVideoView, context: Context) {
        renderer.target = view
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selected) {
                ForEach(Array(model.cameras.enumerated()), id: \.element.id) { i, cam in
                    HStack {
                        Label(cam.name, systemImage: "video")
                        Spacer()
                        if i < 9 {
                            Text("⌘\(i + 1)").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .tag(cam.id)
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190)
        } detail: {
            LiveView(session: model.session,
                     title: model.cameras.first { $0.id == model.selected }?.name ?? "",
                     connectionError: model.connectionError)
        }
    }
}

struct LiveView: View {
    @ObservedObject var session: LiveSession
    let title: String
    let connectionError: String?

    var body: some View {
        ZStack {
            Color.black
            VideoView(renderer: session.renderer)
                .aspectRatio(session.videoSize, contentMode: .fit)

            VStack {
                HStack {
                    StatusBadge(status: session.status, error: connectionError)
                    Spacer()
                    Text(title)
                        .font(.headline)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.5), in: Capsule())
                        .foregroundStyle(.white)
                }
                Spacer()
                HStack {
                    if session.reconnects > 0 {
                        Text("\(session.reconnects) reconnects")
                            .font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Button {
                        session.muted.toggle()
                    } label: {
                        Image(systemName: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 18)
                    }
                    .help(session.muted ? "Unmute (⇧⌘M)" : "Mute (⇧⌘M)")
                    Button {
                        session.reconnect()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Reconnect (⌘R)")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.white)
            }
            .padding(12)
        }
        .frame(minWidth: 480, minHeight: 270)
    }
}

struct StatusBadge: View {
    let status: LiveSession.Status
    let error: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(error ?? status.label)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.black.opacity(0.5), in: Capsule())
        .foregroundStyle(.white)
    }

    private var color: Color {
        if error != nil { return .orange }
        switch status {
        case .live: return .red
        case .failed: return .orange
        case .idle: return .gray
        default: return .yellow
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("haURL") private var url = Config.defaultURL
    @AppStorage("keychainService") private var service = Config.defaultKeychainService

    var body: some View {
        Form {
            TextField("Home Assistant URL", text: $url)
            TextField("Keychain item (token)", text: $service)
            Text("The token is read with /usr/bin/security from this Keychain item. HA_TOKEN in the environment overrides it.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Reconnect") { model.restartConnection() }
        }
        .padding()
        .frame(width: 460)
    }
}
