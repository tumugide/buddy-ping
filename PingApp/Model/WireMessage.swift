import Foundation

struct PingPayload: Codable, Sendable, Equatable {
    let id: UUID
    let fromId: String
    let fromName: String
    let emoji: String
    let sentAt: Date
    let team: String
    /// An optional animated GIF. Apps without GIF support ignore it and show `emoji`.
    var gif: Data? = nil
    /// A GIF found through search, fetched by the receiver from KLIPY.
    var gifURL: URL? = nil
    /// A short note. Only ever held in memory, on both ends.
    var message: String? = nil
}

enum AckState: String, Codable, Sendable {
    /// Receiver is in Focus; the ping is waiting silently in their inbox.
    case queued
    /// Receiver clicked it.
    case seen
}

struct AckPayload: Codable, Sendable, Equatable {
    let pingId: UUID
    let fromId: String
    let state: AckState
    let team: String
}

/// Everything that travels between two Ping apps. Encoded as one JSON object per line.
enum WireMessage: Codable, Sendable, Equatable {
    case ping(PingPayload)
    case ack(AckPayload)

    var team: String {
        switch self {
        case .ping(let p): p.team
        case .ack(let a): a.team
        }
    }

    private enum CodingKeys: String, CodingKey { case type, ping, ack }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "ping": self = .ping(try c.decode(PingPayload.self, forKey: .ping))
        case "ack": self = .ack(try c.decode(AckPayload.self, forKey: .ack))
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "Unknown message type \(other)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .ping(let p):
            try c.encode("ping", forKey: .type)
            try c.encode(p, forKey: .ping)
        case .ack(let a):
            try c.encode("ack", forKey: .type)
            try c.encode(a, forKey: .ack)
        }
    }
}

enum WireCodec {
    static let newline: UInt8 = 0x0A
    /// The longest line a receiver accepts: a maximum-size GIF as base64 (with "/" escaped
    /// in the worst case) plus the rest of the ping.
    static let maxLineBytes = GIF.maxBytes * 8 / 3 + 64 * 1024

    /// JSON plus a trailing newline. JSONEncoder escapes newlines inside strings, so the
    /// only raw newline is the terminator.
    static func encode(_ message: WireMessage) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        var data = try encoder.encode(message)
        data.append(newline)
        return data
    }

    static func decode(_ line: Data) throws -> WireMessage {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(WireMessage.self, from: line)
    }
}

/// Reassembles newline-delimited messages from arbitrary TCP chunks.
struct LineBuffer: Sendable {
    private(set) var pending = Data()

    mutating func append(_ chunk: Data) -> [Data] {
        // Only the new chunk can hold a newline we haven't seen. Rescanning everything
        // would be quadratic for large messages.
        var searchStart = pending.count
        pending.append(chunk)
        var lines: [Data] = []
        while let index = pending[pending.index(pending.startIndex, offsetBy: searchStart)...]
            .firstIndex(of: WireCodec.newline)
        {
            let line = Data(pending[pending.startIndex..<index])
            if !line.isEmpty { lines.append(line) }
            pending = Data(pending[pending.index(after: index)...])
            searchStart = 0
        }
        return lines
    }
}
