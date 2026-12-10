import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// GIF search and your own collection, shown under a teammate's row. Clicking a GIF sends it.
struct GIFPickerView: View {
    let peer: Peer
    @Environment(AppModel.self) private var model
    @Environment(GIFLibrary.self) private var library

    @AppStorage("gifPicker.showsMine") private var showsMine = false

    private let columns = Array(repeating: GridItem(.fixed(70), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Source", selection: $showsMine) {
                Text("Search").tag(false)
                Text("Mine").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if showsMine {
                collection
            } else {
                GIFSearchView(peer: peer)
            }
        }
        .onDisappear { library.errorMessage = nil }
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if library.items.isEmpty {
                Text("Add a .gif file, or copy one and paste it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                        ForEach(library.items) { item in
                            thumbnail(item)
                        }
                    }
                }
                .frame(height: library.items.count > 4 ? 114 : 54)
            }
            HStack {
                Button("Add…", action: chooseFiles)
                Button("Paste", action: paste)
            }
            .controlSize(.small)
            if let error = library.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func thumbnail(_ item: GIFLibrary.Item) -> some View {
        Button {
            model.send(gif: item.data, to: peer)
            model.gifPickerPeerId = nil
        } label: {
            GIFView(data: item.data, maxWidth: 70, maxHeight: 54)
                .frame(width: 70, height: 54)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Send to \(peer.name). Right-click to remove.")
        .accessibilityLabel("Send GIF to \(peer.name)")
        .contextMenu {
            Button("Remove", role: .destructive) { library.remove(item) }
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.gif]
        panel.allowsMultipleSelection = true
        // A menu bar app has to activate itself or the panel opens behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [library] response in
            guard response == .OK else { return }
            MainActor.assumeIsolated { library.add(contentsOf: panel.urls) }
        }
    }

    private func paste() {
        let pasteboard = NSPasteboard.general
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        // A file copied in Finder also carries its icon as an image, so look for files first.
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
            !urls.isEmpty
        {
            library.add(contentsOf: urls)
        } else if let data = pasteboard.data(forType: .init(UTType.gif.identifier)) {
            library.add(data)
        } else {
            library.errorMessage = "There's no GIF on the clipboard."
        }
    }
}
