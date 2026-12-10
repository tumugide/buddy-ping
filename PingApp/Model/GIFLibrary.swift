import CryptoKit
import Foundation
import Observation

/// The GIFs you can send, copied into the app's own folder so they stay available after
/// the original file moves.
@Observable
@MainActor
final class GIFLibrary {
    static let shared = GIFLibrary(directory: defaultDirectory())
    static let capacity = 24

    struct Item: Identifiable, Equatable {
        /// Content hash, so adding the same GIF twice keeps one copy.
        let id: String
        let data: Data
    }

    /// Newest first.
    private(set) var items: [Item] = []
    /// Why the last add failed, if it did.
    var errorMessage: String?

    @ObservationIgnored private let directory: URL

    init(directory: URL) {
        self.directory = directory
        load()
    }

    func add(_ data: Data) {
        if let problem = GIF.problem(with: data) {
            errorMessage = problem.localizedDescription
            return
        }
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url(for: id), options: .atomic)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        errorMessage = nil
        items.removeAll { $0.id == id }
        items.insert(Item(id: id, data: data), at: 0)
        while items.count > Self.capacity, let oldest = items.last {
            remove(oldest)
        }
    }

    func add(contentsOf urls: [URL]) {
        var failure: String?
        for url in urls {
            // Check the size first so a huge file is never read into memory.
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size > GIF.maxBytes {
                failure = GIF.Problem.tooBig.localizedDescription
                continue
            }
            do {
                add(try Data(contentsOf: url))
                failure = errorMessage ?? failure
            } catch {
                failure = error.localizedDescription
            }
        }
        errorMessage = failure
    }

    func remove(_ item: Item) {
        try? FileManager.default.removeItem(at: url(for: item.id))
        items.removeAll { $0.id == item.id }
    }

    private func url(for id: String) -> URL {
        directory.appendingPathComponent(id).appendingPathExtension("gif")
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        items = files
            .filter { $0.pathExtension == "gif" }
            .map { url in
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                return (url: url, date: date ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
            .compactMap { file in
                guard let data = try? Data(contentsOf: file.url) else { return nil }
                return Item(id: file.url.deletingPathExtension().lastPathComponent, data: data)
            }
    }

    private static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = Profile.name.map { "GIFs-\($0)" } ?? "GIFs"
        return support.appendingPathComponent("Ping").appendingPathComponent(folder)
    }
}
