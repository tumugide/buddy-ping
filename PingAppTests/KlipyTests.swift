import Foundation
import Testing

@testable import Ping

@Suite struct KlipyTests {
    @Test func parsesResultsInOrderAndPicksSizes() throws {
        func media(_ name: String, size: Int) -> String {
            #"{"gif":{"url":"https://static.klipy.com/\#(name).gif","size":\#(size),"width":1,"height":1}}"#
        }
        let json = """
        {"result":true,"data":{"has_next":false,"data":[
          {"slug":"one","title":"One","file":{"md":\(media("one-md", size: 100)),"sm":\(media("one-sm", size: 10))}},
          {"slug":"huge","file":{"md":\(media("huge-md", size: GIF.maxBytes + 1)),"sm":\(media("huge-sm", size: 10))}},
          {"type":"ad"}
        ]}}
        """
        let results = try Klipy.parse(Data(json.utf8))
        #expect(results.map(\.id) == ["one", "huge"])
        #expect(results.map(\.url.lastPathComponent) == ["one-md.gif", "huge-sm.gif"])
    }

    @Test func rejectsUnexpectedResponses() {
        #expect(throws: Klipy.Failure.unavailable) { try Klipy.parse(Data("<html>".utf8)) }
    }

    @Test func onlyTrustsKlipyOverHTTPS() {
        #expect(Klipy.isMediaURL(URL(string: "https://static1.klipy.com/a.gif")!))
        for bad in ["http://static.klipy.com/a.gif", "https://klipy.com.evil.test/a.gif",
                    "https://evilklipy.com/a.gif", "file:///etc/passwd"] {
            #expect(!Klipy.isMediaURL(URL(string: bad)!), "\(bad)")
        }
    }

    @Test func buildsTrendingAndSearchRequests() throws {
        let trending = try #require(Klipy.requestURL(query: " ", key: "abc", customerId: "u"))
        #expect(trending.path() == "/api/v1/abc/gifs/trending")
        let search = try #require(Klipy.requestURL(query: "high five", key: "abc", customerId: "u"))
        #expect(search.path() == "/api/v1/abc/gifs/search")
        #expect(search.query()?.contains("q=high%20five") == true)
        #expect(Klipy.requestURL(query: "x", key: "", customerId: "u") == nil)
    }
}
