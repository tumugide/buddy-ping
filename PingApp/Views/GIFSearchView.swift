import SwiftUI

/// Searches KLIPY and sends the chosen GIF to a teammate.
struct GIFSearchView: View {
    let peer: Peer
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [Klipy.Result] = []
    @State private var errorMessage: String?
    @State private var loading = true

    private let columns = Array(repeating: GridItem(.fixed(70), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.klipyKey.isEmpty {
                Text("To search GIFs, add a free KLIPY key under Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Settings") { model.showingSettings = true }
                    .controlSize(.small)
            } else if !peer.acceptsGIFLinks {
                Text("\(peer.name) needs a newer version of Ping for searched GIFs. “Mine” still works.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                search
            }
        }
    }

    @ViewBuilder private var search: some View {
        // KLIPY requires this placeholder and the credit below.
        TextField("Search KLIPY", text: $query)
            .textFieldStyle(.roundedBorder)
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(results) { result in
                    Button {
                        model.send(gifURL: result.url, to: peer)
                        model.gifPickerPeerId = nil
                    } label: {
                        RemoteGIFView(url: result.previewURL, width: 70, height: 54)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(result.title)
                    .accessibilityLabel("Send \(result.title) to \(peer.name)")
                }
            }
        }
        .frame(height: 174)
        .overlay {
            if loading {
                ProgressView().controlSize(.small)
            } else if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            } else if results.isEmpty {
                Text("No GIFs found.").font(.caption).foregroundStyle(.secondary)
            }
        }
        Text("Powered by KLIPY")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .task(id: query) { await load() }
    }

    private func load() async {
        // Wait for typing to pause: test keys allow only 100 searches an hour.
        if !query.isEmpty {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard !Task.isCancelled else { return }
        loading = true
        do {
            let found = try await Klipy.search(query, key: model.klipyKey, customerId: model.klipyCustomerId)
            guard !Task.isCancelled else { return }
            results = found
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            errorMessage = error.localizedDescription
        }
        loading = false
    }
}
