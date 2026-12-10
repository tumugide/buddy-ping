import SwiftUI

/// Pings that arrived silently during Focus.
struct InboxView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("While you were focusing")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.inbox.count > 1 {
                    Button("Mark all seen") { model.acknowledgeInbox() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            ForEach(model.inbox.reversed()) { ping in
                HStack(spacing: 10) {
                    if let gif = ping.gif {
                        GIFView(data: gif, maxWidth: 64, maxHeight: 48)
                            .accessibilityLabel("GIF")
                    } else if let url = ping.gifURL {
                        RemoteGIFView(url: url, width: 64, height: 48)
                            .accessibilityLabel("GIF")
                    } else {
                        Text(ping.emoji).font(.system(size: 22))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ping.fromName).lineLimit(1)
                        Text("\(ping.receivedAt, style: .relative) ago")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Seen") { model.acknowledge(ping) }
                        .controlSize(.small)
                }
            }
        }
    }
}
