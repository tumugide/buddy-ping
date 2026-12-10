import Foundation
import Observation

@MainActor
protocol PingPresenting: AnyObject {
    func setVisible(_ visible: Bool)
}

/// App state. Connects the transport, Focus, the ringer and the alert panel.
@Observable
@MainActor
final class AppModel {
    static let shared = AppModel(
        defaults: Profile.makeDefaults(),
        transport: BonjourTransport(),
        focus: FocusMonitor(),
        ringer: Ringer())

    static let defaultQuickEmojis = "👋☕️🍕👀🚨✅"
    /// Stands in for a GIF in the menu bar, the send status and on older apps.
    static let gifEmoji = "🎞️"
    /// Queued GIFs are held in memory, so only the newest few keep theirs.
    static let maxQueuedGIFs = 20
    static let maxMessageLength = 280
    static let messageEmoji = "💬"

    private enum Keys {
        static let id = "identity.id"
        static let name = "identity.name"
        static let teamCode = "identity.teamCode"
        static let sound = "settings.sound"
        static let quickEmojis = "settings.quickEmojis"
        static let manualDND = "settings.manualDND"
        static let klipyKey = "settings.klipyKey"
        static let klipyCustomerId = "klipy.customerId"
    }

    // MARK: Persisted settings

    let id: String
    private(set) var name: String
    private(set) var teamCode: String
    var soundName: String {
        didSet { defaults.set(soundName, forKey: Keys.sound) }
    }
    var quickEmojiString: String {
        didSet { defaults.set(quickEmojiString, forKey: Keys.quickEmojis) }
    }
    /// Your own KLIPY key. Empty uses the one built into the app, if any.
    var klipyKeyOverride: String {
        didSet { defaults.set(klipyKeyOverride, forKey: Keys.klipyKey) }
    }
    var klipyKey: String {
        let own = klipyKeyOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? Klipy.bundledKey : own
    }
    /// Random, and unrelated to the id teammates see.
    let klipyCustomerId: String
    var manualDND: Bool {
        didSet {
            guard manualDND != oldValue else { return }
            defaults.set(manualDND, forKey: Keys.manualDND)
            focusStateChanged()
        }
    }

    // MARK: Runtime state

    private(set) var peers: [Peer] = []
    private(set) var outgoing: [String: OutgoingPing] = [:]
    /// Pings ringing right now, oldest first.
    private(set) var ringing: [Ping] = []
    /// Pings that arrived during Focus, oldest first.
    private(set) var inbox: [Ping] = []
    private(set) var systemFocused = false
    private(set) var focusAvailability: FocusAvailability = .unknown
    private(set) var transportState: TransportState = .idle
    var showingSettings = false
    /// The teammate whose GIF picker is open. Kept here so it survives the menu closing
    /// while a file is being chosen.
    var gifPickerPeerId: String?
    /// Unsent message text per teammate. Memory only: messages are never written to disk.
    var drafts: [String: String] = [:]

    var identity: Identity { Identity(id: id, name: name, teamCode: teamCode) }
    var isFocused: Bool { manualDND || systemFocused }
    var status: PeerStatus { isFocused ? .focus : .available }
    var isOnboarded: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !teamCode.trimmingCharacters(in: .whitespaces).isEmpty
    }
    var quickEmojis: [String] { Self.parseEmojis(quickEmojiString) }

    // MARK: Dependencies

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let transport: any PeerTransport
    @ObservationIgnored private let focus: any FocusMonitoring
    @ObservationIgnored private let ringer: any Ringing
    @ObservationIgnored var presenter: (any PingPresenting)?
    @ObservationIgnored private var transportStarted = false
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private var inFlight: [UUID: Task<Void, Never>] = [:]

    init(
        defaults: UserDefaults,
        transport: any PeerTransport,
        focus: any FocusMonitoring,
        ringer: any Ringing
    ) {
        self.defaults = defaults
        self.transport = transport
        self.focus = focus
        self.ringer = ringer

        if let existing = defaults.string(forKey: Keys.id) {
            id = existing
        } else {
            id = UUID().uuidString
            defaults.set(id, forKey: Keys.id)
        }
        name = defaults.string(forKey: Keys.name) ?? Self.defaultName()
        teamCode = defaults.string(forKey: Keys.teamCode) ?? ""
        soundName = defaults.string(forKey: Keys.sound) ?? Ringer.defaultSound
        quickEmojiString = defaults.string(forKey: Keys.quickEmojis) ?? Self.defaultQuickEmojis
        manualDND = defaults.bool(forKey: Keys.manualDND)
        klipyKeyOverride = defaults.string(forKey: Keys.klipyKey) ?? ""
        if let existing = defaults.string(forKey: Keys.klipyCustomerId) {
            klipyCustomerId = existing
        } else {
            klipyCustomerId = UUID().uuidString
            defaults.set(klipyCustomerId, forKey: Keys.klipyCustomerId)
        }
    }

    // MARK: Lifecycle

    func start() {
        if eventsTask == nil {
            eventsTask = Task { [weak self, transport] in
                for await event in transport.events {
                    self?.handle(event)
                }
            }
        }
        focus.onUpdate = { [weak self] focused, availability in
            self?.focusAvailability = availability
            guard self?.systemFocused != focused else { return }
            self?.systemFocused = focused
            self?.focusStateChanged()
        }
        focus.start()
        startTransportIfReady()
    }

    func stop() {
        transport.stop()
        transportStarted = false
        ringer.stop()
    }

    func requestFocusAccess() {
        focus.requestAuthorization()
    }

    func updateProfile(name: String, teamCode: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let teamCode = teamCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !teamCode.isEmpty else { return }
        let teamChanged = Identity.hash(teamCode: teamCode) != identity.teamHash
        self.name = name
        self.teamCode = teamCode
        defaults.set(name, forKey: Keys.name)
        defaults.set(teamCode, forKey: Keys.teamCode)
        if teamChanged {
            outgoing = [:]
            drafts = [:]
        }
        if transportStarted {
            transport.update(identity: identity, status: status)
        } else {
            startTransportIfReady()
        }
    }

    private func startTransportIfReady() {
        guard isOnboarded, !transportStarted else { return }
        transportStarted = true
        transport.start(identity: identity, status: status)
    }

    // MARK: Sending

    @discardableResult
    func send(emoji: String, to peer: Peer) -> Task<Void, Never> {
        deliver(emoji: Self.sanitize(emoji: emoji), to: peer)
    }

    @discardableResult
    func send(gif: Data, to peer: Peer) -> Task<Void, Never> {
        deliver(emoji: Self.gifEmoji, gif: gif, to: peer)
    }

    @discardableResult
    func send(gifURL: URL, to peer: Peer) -> Task<Void, Never> {
        deliver(emoji: Self.gifEmoji, gifURL: gifURL, to: peer)
    }

    /// Sends the draft for `peer`, putting it back if it couldn't be delivered.
    @discardableResult
    func sendDraft(to peer: Peer) -> Task<Void, Never>? {
        guard peer.acceptsMessages, let text = Self.sanitize(message: drafts[peer.id]) else { return nil }
        drafts[peer.id] = nil
        let delivery = deliver(emoji: Self.messageEmoji, message: text, to: peer)
        return track { [weak self] in
            await delivery.value
            guard let self, case .failed = outgoing[peer.id]?.state, (drafts[peer.id] ?? "").isEmpty
            else { return }
            drafts[peer.id] = text
        }
    }

    private func deliver(
        emoji: String, gif: Data? = nil, gifURL: URL? = nil, message: String? = nil, to peer: Peer
    ) -> Task<Void, Never> {
        let payload = PingPayload(
            id: UUID(), fromId: id, fromName: name, emoji: emoji,
            sentAt: .now, team: identity.teamHash, gif: gif, gifURL: gifURL,
            message: message)
        outgoing[peer.id] = OutgoingPing(
            id: payload.id, emoji: payload.emoji, state: .sending, sentAt: payload.sentAt)
        return track { [weak self, transport] in
            do {
                try await transport.send(.ping(payload), to: peer.id)
                self?.setOutgoing(peerId: peer.id, pingId: payload.id, state: .delivered, onlyIfSending: true)
            } catch {
                self?.setOutgoing(
                    peerId: peer.id, pingId: payload.id,
                    state: .failed(error.localizedDescription), onlyIfSending: false)
            }
        }
    }

    private func setOutgoing(peerId: String, pingId: UUID, state: OutgoingPing.State, onlyIfSending: Bool) {
        guard var entry = outgoing[peerId], entry.id == pingId else { return }
        if onlyIfSending, entry.state != .sending { return }  // an ack may have beaten us here
        entry.state = state
        outgoing[peerId] = entry
    }

    private func sendAck(for ping: Ping, state: AckState) {
        let ack = AckPayload(pingId: ping.id, fromId: id, state: state, team: identity.teamHash)
        track { [transport] in
            try? await transport.send(.ack(ack), to: ping.fromId)
        }
    }

    @discardableResult
    private func track(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let key = UUID()
        let task = Task { @MainActor [weak self] in
            await work()
            self?.inFlight[key] = nil
        }
        inFlight[key] = task
        return task
    }

    /// Waits for in-flight sends and acks. Used by tests.
    func waitForPendingSends() async {
        while let task = inFlight.values.first {
            await task.value
        }
    }

    // MARK: Receiving

    func handle(_ event: TransportEvent) {
        switch event {
        case .peersChanged(let peers):
            self.peers = peers
        case .stateChanged(let state):
            transportState = state
        case .received(let message):
            handle(message)
        }
    }

    private func handle(_ message: WireMessage) {
        guard message.team == identity.teamHash else { return }
        switch message {
        case .ping(let payload):
            receive(payload)
        case .ack(let ack):
            guard let peerId = outgoing.first(where: { $0.value.id == ack.pingId })?.key else { return }
            // Never downgrade "seen" back to "queued".
            if ack.state == .queued, outgoing[peerId]?.state == .seen { return }
            outgoing[peerId]?.state = ack.state == .seen ? .seen : .queued
        }
    }

    private func receive(_ payload: PingPayload) {
        guard payload.fromId != id,
            !ringing.contains(where: { $0.id == payload.id }),
            !inbox.contains(where: { $0.id == payload.id })
        else { return }

        let ping = Ping(
            id: payload.id,
            fromId: payload.fromId,
            fromName: String(payload.fromName.prefix(64)),
            emoji: Self.sanitize(emoji: payload.emoji),
            sentAt: payload.sentAt,
            receivedAt: .now,
            gif: payload.gif.flatMap { GIF.problem(with: $0) == nil ? $0 : nil },
            gifURL: payload.gifURL.flatMap { Klipy.isMediaURL($0) ? $0 : nil },
            message: Self.sanitize(message: payload.message))

        if isFocused {
            inbox.append(ping)
            trimQueuedGIFs()
            sendAck(for: ping, state: .queued)
        } else {
            ringing.append(ping)
            if ringing.count > 20 {
                // Nothing is stored, so keep the overflow in the inbox rather than losing it.
                inbox.append(contentsOf: ringing.prefix(ringing.count - 20))
                ringing.removeFirst(ringing.count - 20)
                trimQueuedGIFs()
            }
            ringer.start(sound: soundName)
            presenter?.setVisible(true)
        }
    }

    // MARK: Acknowledging

    func acknowledge(_ ping: Ping) {
        let wasPending =
            ringing.contains(where: { $0.id == ping.id }) || inbox.contains(where: { $0.id == ping.id })
        ringing.removeAll { $0.id == ping.id }
        inbox.removeAll { $0.id == ping.id }
        if ringing.isEmpty {
            ringer.stop()
            presenter?.setVisible(false)
        }
        if wasPending { sendAck(for: ping, state: .seen) }
    }

    func acknowledgeAllRinging() {
        for ping in ringing { acknowledge(ping) }
    }

    /// "Got it" on the card: dismisses what was on screen, but never a message that
    /// was still hidden behind "+N more", since it couldn't be read again.
    func acknowledgeRinging(shown: Set<UUID>) {
        for ping in ringing where shown.contains(ping.id) || ping.message == nil {
            acknowledge(ping)
        }
    }

    func acknowledgeInbox() {
        for ping in inbox { acknowledge(ping) }
    }

    // MARK: Focus

    private func focusStateChanged() {
        if isFocused, !ringing.isEmpty {
            // Focus started mid-ring: go quiet and keep the pings for later.
            inbox.append(contentsOf: ringing)
            trimQueuedGIFs()
            ringing.removeAll()
            ringer.stop()
            presenter?.setVisible(false)
        }
        if transportStarted {
            transport.update(identity: identity, status: status)
        }
    }

    private func trimQueuedGIFs() {
        let withGIF = inbox.indices.filter { inbox[$0].gif != nil }
        for index in withGIF.dropLast(Self.maxQueuedGIFs) {
            inbox[index].gif = nil
        }
    }

    // MARK: Helpers

    static func sanitize(emoji: String) -> String {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(trimmed.prefix(4))
        return limited.isEmpty ? "👋" : limited
    }

    static func sanitize(message: String?) -> String? {
        let trimmed = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxMessageLength))
    }

    static func parseEmojis(_ string: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for character in string where !character.isWhitespace {
            let value = String(character)
            if seen.insert(value).inserted { result.append(value) }
            if result.count == 8 { break }
        }
        return result.isEmpty ? parseEmojis(defaultQuickEmojis) : result
    }

    private static func defaultName() -> String {
        let full = NSFullUserName()
        return full.isEmpty ? Host.current().localizedName ?? "Me" : full
    }
}
