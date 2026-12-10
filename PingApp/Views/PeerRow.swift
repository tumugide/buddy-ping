import SwiftUI

struct PeerRow: View {
    let peer: Peer
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(peer.status == .focus ? Color.indigo : Color.green)
                    .frame(width: 8, height: 8)
                Text(peer.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if peer.status == .focus {
                    Text("🌙 Focusing")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("They'll see your ping when their Focus ends. No sound.")
                }
                Spacer(minLength: 4)
                if let outgoing = model.outgoing[peer.id] {
                    OutgoingStatusView(outgoing: outgoing)
                }
            }
            HStack(spacing: 2) {
                ForEach(model.quickEmojis, id: \.self) { emoji in
                    Button(emoji) { model.send(emoji: emoji, to: peer) }
                        .buttonStyle(EmojiButtonStyle())
                        .help("Ping \(peer.name) with \(emoji)")
                        .accessibilityLabel("Ping \(peer.name) with \(emoji)")
                }
                Spacer(minLength: 4)
                gifButton
            }
            if model.gifPickerPeerId == peer.id, peer.acceptsGIFs {
                GIFPickerView(peer: peer)
            }
            // A tooltip on a disabled button is easy to miss, so say why in the row.
            if !peer.acceptsGIFs {
                Text("For GIFs, \(peer.name) needs to update Ping.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var gifButton: some View {
        let isOpen = model.gifPickerPeerId == peer.id && peer.acceptsGIFs
        return Button("GIF") { model.gifPickerPeerId = isOpen ? nil : peer.id }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(isOpen ? .accentColor : nil)
            .disabled(!peer.acceptsGIFs)
            .help(peer.acceptsGIFs
                ? "Ping \(peer.name) with a GIF"
                : "\(peer.name) needs a newer version of Ping to receive GIFs")
            .accessibilityLabel("Ping \(peer.name) with a GIF")
    }
}

private struct OutgoingStatusView: View {
    let outgoing: OutgoingPing

    var body: some View {
        HStack(spacing: 3) {
            Text(outgoing.emoji)
            switch outgoing.state {
            case .sending:
                Text("Sending…").foregroundStyle(.secondary)
            case .delivered:
                Text("Delivered").foregroundStyle(.secondary)
            case .queued:
                Text("Queued 🌙").foregroundStyle(.indigo)
            case .seen:
                Text("Seen ✓").foregroundStyle(.green)
            case .failed(let reason):
                Text("Failed").foregroundStyle(.red).help(reason)
            }
        }
        .font(.caption)
        .lineLimit(1)
    }
}

struct EmojiButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EmojiButtonBody(configuration: configuration)
    }
}

private struct EmojiButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 20))
            .frame(width: 32, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.08 : 0)))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering = $0 }
            .contentShape(Rectangle())
    }
}
