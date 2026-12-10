import Foundation
import Network

/// Finds teammates on the local network with Bonjour and talks to them over TCP.
///
/// Each app advertises `_pingapp._tcp` with a TXT record describing itself
/// (id, name, team hash, focus status) and browses for everyone else. Sending opens a
/// short-lived connection, writes one JSON line and closes.
///
/// All mutable state is confined to `queue`.
final class BonjourTransport: PeerTransport, @unchecked Sendable {
    static let serviceType = "_pingapp._tcp"
    static let protocolVersion = "1"

    let events: AsyncStream<TransportEvent>
    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let queue = DispatchQueue(label: "dev.ping.transport.bonjour")

    private var identity: Identity?
    private var status: PeerStatus = .available
    private var running = false
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var lastResults: Set<NWBrowser.Result> = []
    private var endpoints: [String: NWEndpoint] = [:]
    private var inbound: [ObjectIdentifier: NWConnection] = [:]

    init() {
        (events, continuation) = AsyncStream<TransportEvent>.makeStream()
    }

    deinit {
        continuation.finish()
    }

    // MARK: PeerTransport

    func start(identity: Identity, status: PeerStatus) {
        queue.async {
            self.identity = identity
            self.status = status
            self.running = true
            self.startListener()
            self.startBrowser()
        }
    }

    func update(identity: Identity, status: PeerStatus) {
        queue.async {
            self.identity = identity
            self.status = status
            // Updating the service re-publishes the TXT record, so peers see the change live.
            self.listener?.service = self.makeService()
            self.publishPeers()
        }
    }

    func stop() {
        queue.sync {
            running = false
            listener?.cancel()
            listener = nil
            browser?.cancel()
            browser = nil
            inbound.values.forEach { $0.cancel() }
            inbound.removeAll()
            lastResults = []
            endpoints = [:]
        }
        continuation.yield(.peersChanged([]))
        continuation.yield(.stateChanged(.idle))
    }

    func send(_ message: WireMessage, to peerId: String) async throws {
        let data = try WireCodec.encode(message)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                guard let endpoint = self.endpoints[peerId] else {
                    cont.resume(throwing: TransportError.peerUnavailable)
                    return
                }
                let once = ResumeOnce(cont)
                let connection = NWConnection(to: endpoint, using: Self.parameters())
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        connection.send(
                            content: data, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { error in
                                if let error { once.resume(throwing: error) } else { once.resume() }
                                connection.cancel()
                            })
                    case .waiting(let error), .failed(let error):
                        once.resume(throwing: error)
                        connection.cancel()
                    case .cancelled:
                        connection.stateUpdateHandler = nil
                    default:
                        break
                    }
                }
                connection.start(queue: self.queue)
                // GIFs are megabytes, so give them longer on slow Wi-Fi.
                let timeout: TimeInterval = data.count > 64 * 1024 ? 30 : 8
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    if once.resume(throwing: TransportError.timeout) { connection.cancel() }
                }
            }
        }
    }

    // MARK: Listener (advertise + accept)

    private static func parameters() -> NWParameters {
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        return params
    }

    private func makeService() -> NWListener.Service? {
        guard let identity else { return nil }
        var txt = NWTXTRecord()
        txt["v"] = Self.protocolVersion
        txt["id"] = identity.id
        txt["name"] = String(identity.name.prefix(60))
        txt["team"] = identity.teamHash
        txt["status"] = status.rawValue
        txt["msg"] = "1"
        // 1: GIFs inside the ping. 2: also GIF links.
        txt["gif"] = "2"
        return NWListener.Service(name: identity.id, type: Self.serviceType, txtRecord: txt)
    }

    private func startListener() {
        listener?.cancel()
        listener = nil
        guard running else { return }
        do {
            let listener = try NWListener(using: Self.parameters())
            listener.service = makeService()
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            let token = ObjectIdentifier(listener)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.continuation.yield(.stateChanged(.online))
                case .failed(let error):
                    self.continuation.yield(.stateChanged(.failed(error.localizedDescription)))
                    self.retry { [weak self] in
                        guard let self, self.listener.map(ObjectIdentifier.init) == token else { return }
                        self.startListener()
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            continuation.yield(.stateChanged(.failed(error.localizedDescription)))
            retry { [weak self] in self?.startListener() }
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        inbound[key] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.inbound[key] = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: LineBuffer())
        // Senders close right after writing; this only reaps misbehaving connections.
        queue.asyncAfter(deadline: .now() + 45) { connection.cancel() }
    }

    private func receive(on connection: NWConnection, buffer: LineBuffer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data, !data.isEmpty {
                for line in buffer.append(data) {
                    if let message = try? WireCodec.decode(line) {
                        self.continuation.yield(.received(message))
                    }
                }
            }
            if isComplete || error != nil || buffer.pending.count > WireCodec.maxLineBytes {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    // MARK: Browser (discover)

    private func startBrowser() {
        browser?.cancel()
        browser = nil
        guard running else { return }
        let params = NWParameters()
        params.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.lastResults = results
            self?.publishPeers()
        }
        let token = ObjectIdentifier(browser)
        browser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .failed(let error) = state {
                self.continuation.yield(.stateChanged(.failed(error.localizedDescription)))
                self.retry { [weak self] in
                    guard let self, self.browser.map(ObjectIdentifier.init) == token else { return }
                    self.startBrowser()
                }
            }
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    private func publishPeers() {
        guard let identity else { return }
        var peers: [String: Peer] = [:]
        var endpoints: [String: NWEndpoint] = [:]
        for result in lastResults {
            guard case let .bonjour(txt) = result.metadata,
                let id = txt["id"], id != identity.id,
                txt["team"] == identity.teamHash
            else { continue }
            // The same service can show up once per interface (Wi-Fi, Ethernet, AWDL...).
            endpoints[id] = endpoints[id] ?? result.endpoint
            peers[id] = Peer(
                id: id,
                name: txt["name"] ?? "Unknown",
                status: PeerStatus(rawValue: txt["status"] ?? "") ?? .available,
                acceptsGIFs: ["1", "2"].contains(txt["gif"] ?? ""),
                acceptsGIFLinks: txt["gif"] == "2",
                acceptsMessages: txt["msg"] == "1")
        }
        self.endpoints = endpoints
        let sorted = peers.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        continuation.yield(.peersChanged(sorted))
    }

    private func retry(_ work: @escaping @Sendable () -> Void) {
        queue.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard self?.running == true else { return }
            work()
        }
    }
}

/// Resumes a continuation at most once, whichever of success, failure or timeout comes first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    @discardableResult
    func resume(throwing error: Error? = nil) -> Bool {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        guard let cont else { return false }
        if let error { cont.resume(throwing: error) } else { cont.resume() }
        return true
    }

    @discardableResult
    func resume() -> Bool { resume(throwing: nil) }
}
