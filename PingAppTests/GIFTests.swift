import Foundation
import Testing

@testable import Ping

/// A 1×1 transparent GIF.
let tinyGIF = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")!

@Suite struct GIFTests {
    @Test func acceptsARealGIFOnly() {
        #expect(GIF.problem(with: tinyGIF) == nil)
        #expect(GIF.pixelSize(of: tinyGIF) == CGSize(width: 1, height: 1))
        #expect(GIF.problem(with: Data("hello".utf8)) == .notAGIF)
        #expect(GIF.problem(with: Data(count: GIF.maxBytes + 1)) == .tooBig)
    }

    @Test func rejectsHugeDimensions() {
        var wide = tinyGIF
        // Logical screen width and image width, little-endian 4096.
        let imageDescriptor = wide.firstIndex(of: 0x2C)!
        wide[7] = 0x10
        wide[6] = 0
        wide[imageDescriptor + 6] = 0x10
        wide[imageDescriptor + 5] = 0
        #expect(GIF.problem(with: wide) == .tooLarge)
    }

    @Test func maximumSizeGIFFitsOnTheWire() throws {
        // 0xFF bytes encode to "/", which JSON escapes to two characters: the worst case.
        let ping = WireMessage.ping(
            PingPayload(
                id: UUID(), fromId: "a", fromName: "Ada", emoji: "🎞️", sentAt: Date(timeIntervalSince1970: 1),
                team: "abc", gif: Data(repeating: 0xFF, count: GIF.maxBytes)))
        let data = try WireCodec.encode(ping)
        #expect(data.count <= WireCodec.maxLineBytes)

        var buffer = LineBuffer()
        var lines: [Data] = []
        var index = 0
        while index < data.count {
            let end = min(index + 64 * 1024, data.count)
            lines += buffer.append(data.subdata(in: index..<end))
            index = end
        }
        #expect(try lines.map { try WireCodec.decode($0) } == [ping])
    }
}

@Suite @MainActor struct GIFLibraryTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("PingGIFTests-\(UUID().uuidString)")

    @Test func addsOnceSurvivesReloadAndRemoves() {
        let library = GIFLibrary(directory: directory)
        library.add(tinyGIF)
        library.add(tinyGIF)
        #expect(library.items.count == 1)
        #expect(GIFLibrary(directory: directory).items == library.items)

        library.remove(library.items[0])
        #expect(GIFLibrary(directory: directory).items.isEmpty)
    }

    @Test func reportsWhyAnAddFailed() {
        let library = GIFLibrary(directory: directory)
        library.add(Data("nope".utf8))
        #expect(library.items.isEmpty)
        #expect(library.errorMessage != nil)
    }
}
