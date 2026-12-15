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

/// The whole window: video edge to edge. Status shows while not live; the
/// title and controls appear on hover.
struct LiveView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var session: LiveSession
    @State private var hovering = false

    private var title: String {
        model.cameras.first { $0.id == model.selected }?.name ?? ""
    }

    var body: some View {
        ZStack {
            Color.black
            VideoView(renderer: session.renderer)
                .aspectRatio(session.videoSize, contentMode: .fit)

            VStack {
                HStack {
                    Spacer()
                    if session.status != .live || model.connectionError != nil || hovering {
                        StatusBadge(status: session.status, error: model.connectionError)
                    }
                }
                Spacer()
                if hovering {
                    HStack(spacing: 12) {
                        Button { model.step(-1) } label: { Image(systemName: "chevron.left") }
                            .help("Previous camera (⌘[)")
                        Text(title).font(.headline)
                        Button { model.step(1) } label: { Image(systemName: "chevron.right") }
                            .help("Next camera (⌘])")
                        Spacer()
                        if session.reconnects > 0 {
                            Text("\(session.reconnects) reconnects")
                                .font(.caption).foregroundStyle(.white.opacity(0.6))
                        }
                        Button { session.muted.toggle() } label: {
                            Image(systemName: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .frame(width: 18)
                        }
                        .help(session.muted ? "Unmute (⇧⌘M)" : "Mute (⇧⌘M)")
                        Button { session.reconnect() } label: { Image(systemName: "arrow.clockwise") }
                            .help("Reconnect (⌘R)")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.55), in: Capsule())
                    .buttonStyle(.borderless)
                    .foregroundStyle(.white)
                }
            }
            .padding(10)
        }
        .frame(minWidth: 320, minHeight: 180)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onChange(of: session.videoSize) { _, size in
            // Keep the window the video's shape, so there are no black bars.
            model.window?.contentAspectRatio = size
        }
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
