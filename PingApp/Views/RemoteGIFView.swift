import SwiftUI

/// A GIF loaded straight from KLIPY into memory. Takes up the same space before and after
/// loading, so nothing jumps.
struct RemoteGIFView: View {
    let url: URL
    let width: CGFloat
    let height: CGFloat
    @State private var data: Data?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let data {
                GIFView(data: data, maxWidth: width, maxHeight: height)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: width, height: height)
        .task(id: url) {
            data = nil
            failed = false
            guard Klipy.isMediaURL(url) else { failed = true; return }
            let loaded = await Self.load(url)
            guard !Task.isCancelled else { return }
            data = loaded
            failed = loaded == nil
        }
    }

    /// Memory-only: nothing is written to disk.
    private static let session = URLSession(configuration: .ephemeral)

    private static func load(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url, delegate: KlipyOnly()),
            (response as? HTTPURLResponse)?.statusCode == 200,
            GIF.problem(with: data) == nil
        else { return nil }
        return data
    }

    /// Refuses redirects that leave KLIPY.
    private final class KlipyOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            request.url.map(Klipy.isMediaURL) == true ? request : nil
        }
    }
}
