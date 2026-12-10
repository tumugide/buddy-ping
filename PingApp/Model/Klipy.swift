import Foundation

/// GIF search through KLIPY, the successor to Google's retired Tenor API.
///
/// KLIPY requires media to be loaded straight from its own URLs and not stored, so a ping
/// carries the URL and each Mac fetches the GIF itself. Results stay in KLIPY's order.
/// https://docs.klipy.com/integration-requirements
enum Klipy {
    struct Result: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        /// Small rendition for the search grid.
        let previewURL: URL
        /// The one that gets sent.
        let url: URL
    }

    enum Failure: LocalizedError, Equatable {
        case badKey, rateLimited, unavailable

        var errorDescription: String? {
            switch self {
            case .badKey: "KLIPY didn't accept that key."
            case .rateLimited: "Too many searches for now. Try again later."
            case .unavailable: "Couldn't reach KLIPY."
            }
        }
    }

    /// A key baked into release builds, if there is one.
    static var bundledKey: String {
        Bundle.main.object(forInfoDictionaryKey: "PingKlipyKey") as? String ?? ""
    }

    /// Only KLIPY's own hosts are ever fetched, so a ping can't make your Mac call
    /// an arbitrary address.
    static func isMediaURL(_ url: URL) -> Bool {
        url.scheme == "https" && (url.host()?.lowercased().hasSuffix(".klipy.com") ?? false)
    }

    /// Trending GIFs when `query` is empty.
    static func requestURL(query: String, key: String, customerId: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_"))),
            !key.isEmpty,
            var components = URLComponents(
                string: "https://api.klipy.com/api/v1/\(key)/gifs/\(query.isEmpty ? "trending" : "search")")
        else { return nil }
        components.queryItems = [
            URLQueryItem(name: "per_page", value: "24"),
            URLQueryItem(name: "customer_id", value: customerId),
            // Strictest filter: this is for work.
            URLQueryItem(name: "content_filter", value: "high"),
        ]
        if !query.isEmpty { components.queryItems?.append(URLQueryItem(name: "q", value: query)) }
        return components.url
    }

    static func search(_ query: String, key: String, customerId: String) async throws -> [Result] {
        guard let url = requestURL(query: query, key: key, customerId: customerId) else { throw Failure.badKey }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: url)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Failure.unavailable
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try parse(data)
        case 401, 403, 404: throw Failure.badKey
        case 429: throw Failure.rateLimited
        default: throw Failure.unavailable
        }
    }

    static func parse(_ data: Data) throws -> [Result] {
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else { throw Failure.unavailable }
        return body.data.data.compactMap { item in
            guard let slug = item.slug,
                let preview = (item.file?.sm ?? item.file?.xs)?.gif,
                // Prefer medium, unless it's too big for the receiver to accept.
                let sent = [item.file?.md?.gif, preview].compactMap({ $0 })
                    .first(where: { ($0.size ?? 0) <= GIF.maxBytes }),
                isMediaURL(preview.url), isMediaURL(sent.url)
            else { return nil }
            return Result(id: slug, title: item.title ?? "GIF", previewURL: preview.url, url: sent.url)
        }
    }

    private struct Body: Decodable {
        struct Page: Decodable { let data: [Item] }
        struct Item: Decodable {
            let slug: String?
            let title: String?
            let file: Sizes?
        }
        struct Sizes: Decodable { let md, sm, xs: Formats? }
        struct Formats: Decodable { let gif: Media? }
        struct Media: Decodable {
            let url: URL
            let size: Int?
        }
        let data: Page
    }
}
