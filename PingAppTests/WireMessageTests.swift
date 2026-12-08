import Foundation
import Testing

@testable import Ping

@Suite struct WireMessageTests {
    let ping = WireMessage.ping(
        PingPayload(
            id: UUID(), fromId: "a", fromName: "Ada\nLovelace", emoji: "👋",
            sentAt: Date(timeIntervalSince1970: 1_700_000_000.123), team: "abc"))
    let ack = WireMessage.ack(AckPayload(pingId: UUID(), fromId: "b", state: .seen, team: "abc"))

    @Test func roundTripsPingAndAck() throws {
        for message in [ping, ack] {
            let data = try WireCodec.encode(message)
            #expect(data.last == WireCodec.newline)
            #expect(data.filter { $0 == WireCodec.newline }.count == 1, "only the terminator is a raw newline")
            #expect(try WireCodec.decode(data.dropLast()) == message)
        }
    }

    @Test func rejectsUnknownType() {
        let line = Data(#"{"type":"nope"}"#.utf8)
        #expect(throws: DecodingError.self) { try WireCodec.decode(line) }
    }

    @Test func reassemblesLinesSplitAcrossChunks() throws {
        let stream = try WireCodec.encode(ping) + WireCodec.encode(ack)
        var buffer = LineBuffer()
        var lines: [Data] = []
        // Feed 3 bytes at a time.
        var index = stream.startIndex
        while index < stream.endIndex {
            let end = stream.index(index, offsetBy: 3, limitedBy: stream.endIndex) ?? stream.endIndex
            lines += buffer.append(Data(stream[index..<end]))
            index = end
        }
        let decoded = try lines.map { try WireCodec.decode($0) }
        #expect(decoded == [ping, ack])
        #expect(buffer.pending.isEmpty)
    }

    @Test func handlesSeveralLinesInOneChunkAndKeepsRemainder() throws {
        let full = try WireCodec.encode(ping) + WireCodec.encode(ack)
        let partial = Data("{\"type\":".utf8)
        var buffer = LineBuffer()
        let lines = buffer.append(full + partial)
        #expect(lines.count == 2)
        #expect(buffer.pending == partial)
    }
}

@Suite struct IdentityTests {
    @Test func teamHashIsNormalized() {
        #expect(Identity.hash(teamCode: "Design Crew") == Identity.hash(teamCode: "  design crew \n"))
    }

    @Test func differentTeamsDiffer() {
        #expect(Identity.hash(teamCode: "alpha") != Identity.hash(teamCode: "beta"))
    }

    @Test func hashIsShortHexAndHidesCode() {
        let hash = Identity.hash(teamCode: "secret-team")
        #expect(hash.count == 16)
        #expect(hash.allSatisfy { $0.isHexDigit })
        #expect(!hash.contains("secret"))
    }
}
