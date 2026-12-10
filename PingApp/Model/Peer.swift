import Foundation

enum PeerStatus: String, Codable, Sendable {
    case available
    case focus
}

/// A teammate discovered by a transport.
struct Peer: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var status: PeerStatus
    /// Older versions of Ping drop large messages, so GIFs are only offered when advertised.
    var acceptsGIFs = false
    /// Also understands GIFs sent as a link.
    var acceptsGIFLinks = false
    var acceptsMessages = false
}

/// A ping someone sent us.
struct Ping: Identifiable, Hashable, Sendable {
    let id: UUID
    let fromId: String
    let fromName: String
    let emoji: String
    let sentAt: Date
    let receivedAt: Date
    var gif: Data? = nil
    var gifURL: URL? = nil
    var message: String? = nil
}

/// The last ping we sent to a given teammate, and how far it got.
struct OutgoingPing: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case sending
        case delivered
        case queued
        case seen
        case failed(String)
    }

    let id: UUID
    let emoji: String
    var state: State
    let sentAt: Date
}
