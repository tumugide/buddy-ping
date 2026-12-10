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
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.inbox.reversed()) { ping in
                        row(ping)
                    }
                }
            }
            .frame(maxHeight: 240)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ ping: Ping) -> some View {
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
                        if let message = ping.message {
                            Text(message)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    Button("Seen") { model.acknowledge(ping) }
                        .controlSize(.small)
                }
    }
}
