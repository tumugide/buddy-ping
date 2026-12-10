import Foundation
import Testing

@testable import Ping

// MARK: Fakes

final class FakeTransport: PeerTransport, @unchecked Sendable {
    let events: AsyncStream<TransportEvent>
    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let lock = NSLock()
    private var _sent: [(WireMessage, String)] = []
    private var _updates: [PeerStatus] = []
    var failSends = false

    var sent: [(message: WireMessage, to: String)] { lock.withLock { _sent.map { ($0.0, $0.1) } } }
    var statusUpdates: [PeerStatus] { lock.withLock { _updates } }

    init() { (events, continuation) = AsyncStream<TransportEvent>.makeStream() }

    func start(identity: Identity, status: PeerStatus) {}
    func update(identity: Identity, status: PeerStatus) { lock.withLock { _updates.append(status) } }
    func stop() {}
    func send(_ message: WireMessage, to peerId: String) async throws {
        if failSends { throw TransportError.peerUnavailable }
        lock.withLock { _sent.append((message, peerId)) }
    }
}

@MainActor final class FakeFocus: FocusMonitoring {
    var onUpdate: ((Bool, FocusAvailability) -> Void)?
    func start() {}
    func requestAuthorization() {}
    func set(_ focused: Bool) { onUpdate?(focused, .authorized) }
}

@MainActor final class FakeRinger: Ringing {
    private(set) var isRinging = false
    private(set) var startCount = 0
    func start(sound: String) { isRinging = true; startCount += 1 }
    func stop() { isRinging = false }
}

@MainActor final class FakePresenter: PingPresenting {
    private(set) var visible = false
    func setVisible(_ visible: Bool) { self.visible = visible }
}

// MARK: Tests

@Suite @MainActor struct AppModelTests {
    let transport = FakeTransport()
    let focus = FakeFocus()
    let ringer = FakeRinger()
    let presenter = FakePresenter()
    let model: AppModel
    let team = "test-team"

    init() {
        let defaults = UserDefaults(suiteName: "PingAppTests.\(UUID().uuidString)")!
        model = AppModel(defaults: defaults, transport: transport, focus: focus, ringer: ringer)
        model.presenter = presenter
        model.updateProfile(name: "Me", teamCode: team)
        model.start()
    }

    private func incoming(from sender: String = "bob", emoji: String = "👋", team: String? = nil) -> PingPayload {
        PingPayload(
            id: UUID(), fromId: sender, fromName: sender.capitalized, emoji: emoji, sentAt: .now,
            team: team ?? Identity.hash(teamCode: self.team))
    }

    private var acksSent: [AckPayload] {
        transport.sent.compactMap { if case .ack(let a) = $0.message { a } else { nil } }
    }

    @Test func pingRingsWhenAvailable() {
        model.handle(.received(.ping(incoming())))
        #expect(model.ringing.count == 1)
        #expect(ringer.isRinging)
        #expect(presenter.visible)
        #expect(model.inbox.isEmpty)
    }

    @Test func acknowledgingStopsRingingAndSendsSeen() async {
        let payload = incoming()
        model.handle(.received(.ping(payload)))
        model.acknowledge(model.ringing[0])
        await model.waitForPendingSends()

        #expect(!ringer.isRinging)
        #expect(!presenter.visible)
        #expect(model.ringing.isEmpty)
        #expect(acksSent.map(\.state) == [.seen])
        #expect(acksSent.first?.pingId == payload.id)
        #expect(transport.sent.first?.to == "bob")
    }

    @Test func ringerKeepsGoingUntilEveryPingIsDismissed() {
        model.handle(.received(.ping(incoming(from: "bob"))))
        model.handle(.received(.ping(incoming(from: "carol"))))
        model.acknowledge(model.ringing[0])
        #expect(ringer.isRinging)
        model.acknowledgeAllRinging()
        #expect(!ringer.isRinging)
    }

    @Test func pingIsQueuedSilentlyDuringManualDND() async {
        model.manualDND = true
        model.handle(.received(.ping(incoming())))
        await model.waitForPendingSends()

        #expect(model.ringing.isEmpty)
        #expect(model.inbox.count == 1)
        #expect(ringer.startCount == 0)
        #expect(!presenter.visible)
        #expect(acksSent.map(\.state) == [.queued])
    }

    @Test func pingIsQueuedSilentlyDuringSystemFocus() {
        focus.set(true)
        model.handle(.received(.ping(incoming())))
        #expect(model.inbox.count == 1)
        #expect(ringer.startCount == 0)
    }

    @Test func focusStartingMidRingSilencesAndQueues() {
        model.handle(.received(.ping(incoming())))
        focus.set(true)
        #expect(!ringer.isRinging)
        #expect(!presenter.visible)
        #expect(model.ringing.isEmpty)
        #expect(model.inbox.count == 1)
    }

    @Test func focusChangesArePublishedToPeers() {
        model.manualDND = true
        focus.set(true)
        model.manualDND = false
        focus.set(false)
        #expect(transport.statusUpdates == [.focus, .focus, .focus, .available])
    }

    @Test func ignoresOtherTeamsDuplicatesAndSelf() {
        model.handle(.received(.ping(incoming(team: Identity.hash(teamCode: "other")))))
        let payload = incoming()
        model.handle(.received(.ping(payload)))
        model.handle(.received(.ping(payload)))
        model.handle(.received(.ping(incoming(from: model.id))))
        #expect(model.ringing.count == 1)
    }

    @Test func sendingTracksDeliveryThenAcks() async {
        let peer = Peer(id: "bob", name: "Bob", status: .available)
        await model.send(emoji: "☕️", to: peer).value
        #expect(model.outgoing["bob"]?.state == .delivered)

        guard case .ping(let sent)? = transport.sent.last?.message else {
            Issue.record("expected a ping to be sent")
            return
        }
        #expect(sent.emoji == "☕️")
        #expect(sent.team == Identity.hash(teamCode: team))

        let hash = Identity.hash(teamCode: team)
        model.handle(.received(.ack(AckPayload(pingId: sent.id, fromId: "bob", state: .queued, team: hash))))
        #expect(model.outgoing["bob"]?.state == .queued)
        model.handle(.received(.ack(AckPayload(pingId: sent.id, fromId: "bob", state: .seen, team: hash))))
        #expect(model.outgoing["bob"]?.state == .seen)
        // A late "queued" never downgrades "seen".
        model.handle(.received(.ack(AckPayload(pingId: sent.id, fromId: "bob", state: .queued, team: hash))))
        #expect(model.outgoing["bob"]?.state == .seen)
    }

    @Test func sendFailureIsShown() async {
        transport.failSends = true
        await model.send(emoji: "👋", to: Peer(id: "bob", name: "Bob", status: .available)).value
        guard case .failed? = model.outgoing["bob"]?.state else {
            Issue.record("expected failed state")
            return
        }
    }

    @Test func sendingAGIFPutsItInThePing() async {
        await model.send(gif: tinyGIF, to: Peer(id: "bob", name: "Bob", status: .available, acceptsGIFs: true)).value
        guard case .ping(let sent)? = transport.sent.last?.message else {
            Issue.record("expected a ping to be sent")
            return
        }
        #expect(sent.gif == tinyGIF)
        #expect(sent.emoji == AppModel.gifEmoji)
        #expect(model.outgoing["bob"]?.state == .delivered)
    }

    @Test func receivedGIFIsKeptAndInvalidDataIsDropped() {
        var good = incoming(from: "bob")
        good.gif = tinyGIF
        var bad = incoming(from: "carol")
        bad.gif = Data("not a gif".utf8)
        model.handle(.received(.ping(good)))
        model.handle(.received(.ping(bad)))
        #expect(model.ringing.map(\.gif) == [tinyGIF, nil])
    }

    @Test func onlyTheNewestQueuedGIFsAreKept() {
        model.manualDND = true
        for _ in 0..<(AppModel.maxQueuedGIFs + 2) {
            var payload = incoming()
            payload.gif = tinyGIF
            model.handle(.received(.ping(payload)))
        }
        #expect(model.inbox.count == AppModel.maxQueuedGIFs + 2)
        #expect(model.inbox.prefix(2).allSatisfy { $0.gif == nil })
        #expect(model.inbox.dropFirst(2).allSatisfy { $0.gif == tinyGIF })
    }

    @Test func sendingASearchedGIFSendsOnlyItsLink() async {
        let url = URL(string: "https://static.klipy.com/a.gif")!
        await model.send(gifURL: url, to: Peer(id: "bob", name: "Bob", status: .available)).value
        guard case .ping(let sent)? = transport.sent.last?.message else {
            Issue.record("expected a ping to be sent")
            return
        }
        #expect(sent.gifURL == url)
        #expect(sent.gif == nil)
    }

    @Test func onlyKlipyLinksAreAccepted() {
        var good = incoming(from: "bob")
        good.gifURL = URL(string: "https://static.klipy.com/a.gif")
        var bad = incoming(from: "carol")
        bad.gifURL = URL(string: "https://example.com/a.gif")
        model.handle(.received(.ping(good)))
        model.handle(.received(.ping(bad)))
        #expect(model.ringing.map(\.gifURL) == [good.gifURL, nil])
    }

    private let messagingBob = Peer(id: "bob", name: "Bob", status: .available, acceptsMessages: true)

    @Test func sendingAMessageClearsTheDraft() async {
        model.drafts["bob"] = "  lunch?  "
        await model.sendDraft(to: messagingBob)?.value
        guard case .ping(let sent)? = transport.sent.last?.message else {
            Issue.record("expected a ping to be sent")
            return
        }
        #expect(sent.message == "lunch?")
        #expect(sent.emoji == AppModel.messageEmoji)
        #expect(model.drafts["bob"] == nil)
    }

    @Test func aFailedMessageComesBackAsADraft() async {
        transport.failSends = true
        model.drafts["bob"] = "lunch?"
        await model.sendDraft(to: messagingBob)?.value
        #expect(model.drafts["bob"] == "lunch?")
    }

    @Test func receivedMessagesAreTrimmedAndCapped() {
        var payload = incoming()
        payload.message = String(repeating: "a", count: 1000)
        model.handle(.received(.ping(payload)))
        #expect(model.ringing.first?.message?.count == AppModel.maxMessageLength)
    }

    @Test func gotItKeepsMessagesThatWereNotShown() {
        var hidden = incoming(from: "bob")
        hidden.message = "unread"
        model.handle(.received(.ping(hidden)))
        model.handle(.received(.ping(incoming(from: "carol"))))
        model.acknowledgeRinging(shown: [])
        #expect(model.ringing.map(\.message) == ["unread"])
        #expect(ringer.isRinging)
    }

    @Test func messagesAreNeverWrittenToDisk() {
        let suite = "PingAppTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let model = AppModel(defaults: defaults, transport: transport, focus: focus, ringer: ringer)
        model.updateProfile(name: "Me", teamCode: team)
        model.drafts["bob"] = "secret draft"
        var payload = incoming()
        payload.message = "secret message"
        model.handle(.received(.ping(payload)))
        let stored = String(describing: defaults.persistentDomain(forName: suite) ?? [:])
        #expect(!stored.contains("secret"))
    }

    @Test func emojiParsingAndSanitizing() {
        #expect(AppModel.parseEmojis("👋 ☕️👋🍕") == ["👋", "☕️", "🍕"])
        #expect(AppModel.parseEmojis("   ") == AppModel.parseEmojis(AppModel.defaultQuickEmojis))
        #expect(AppModel.sanitize(emoji: "  ") == "👋")
        #expect(AppModel.sanitize(emoji: "👨‍👩‍👧‍👦") == "👨‍👩‍👧‍👦")
        #expect(AppModel.sanitize(emoji: String(repeating: "a", count: 100)).count == 4)
    }
}
