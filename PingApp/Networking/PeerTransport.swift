import Foundation

enum TransportState: Sendable, Equatable {
    case idle
    case online
    case failed(String)
}

enum TransportEvent: Sendable {
    case peersChanged([Peer])
    case received(WireMessage)
    case stateChanged(TransportState)
}

enum TransportError: LocalizedError {
    case peerUnavailable
    case timeout

    var errorDescription: String? {
        switch self {
        case .peerUnavailable: "Teammate is no longer reachable."
        case .timeout: "Timed out reaching teammate."
        }
    }
}

/// A way of finding teammates and exchanging messages with them.
/// v1 ships `BonjourTransport` (same network). An internet relay can conform later and
/// feed into the same peer list.
protocol PeerTransport: AnyObject, Sendable {
    var events: AsyncStream<TransportEvent> { get }
    func start(identity: Identity, status: PeerStatus)
    func update(identity: Identity, status: PeerStatus)
    func stop()
    func send(_ message: WireMessage, to peerId: String) async throws
}
