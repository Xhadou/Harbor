import Foundation
import Testing
@testable import HarborKit

/// What is asked of the service's near address, and when the service itself is.
struct NearDoorTests {
    private let far = "https://far.test", near = "https://near.test"

    private final class Net: @unchecked Sendable {
        let asked = Locked<[String]>([])
        let answers: [String: HTTPResponse]
        init(_ answers: [String: HTTPResponse]) { self.answers = answers }
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            asked.withLock { $0.append(r.url) }
            guard let a = answers[r.url] else { throw Unreachable() }
            return a
        }
    }

    private func door(_ now: @escaping @Sendable () -> Int = { 0 }) -> NearDoor { NearDoor(far: far, near: near, now: now) }

    @Test func thePublicOnesGoNearAndNothingElse() {
        let d = door()
        for path in [
            "/rank/manifest.json", "/api/imdb/title/tt0111161", "/api/imdb/episodes/tt0903747", "/api/tvdb/v4/search/remoteid/tt0903747",
            "/api/tvdb/v4/series/81189/extended?short=true", "/api/tvdb/v4/series/81189/episodes/default?page=0",
            "/api/tvdb/v4/series/81189/episodes/default/eng?page=12", "/api/tvdb/v4/seasons/30272/extended", "/api/tvdb/v4/seasons/30272/translations/eng",
        ] { #expect(d.request(for: HTTPRequest("GET", far + path, headers: ["Accept": "application/json"]))?.url == near + path) }
        for path in [
            "/sync/v1/state", "/sync/v1/state?since=1", "/identity/api/me", "/themes/api/friends", "/api/simkl/ratings?ids=imdb%3Att1", "/titles/meta/movie/tt1.json",
            "/api/tvdb/v4/search?query=what%20was%20typed", "/api/tvdb/v4/login", "/rank/../sync/v1/state", "/api/imdb/title/tt1/../../x", "/tv/abc",
            "/api/tvdb/v4/series/81189/extended?short=true&x=1", "/api/imdb/title/tt1\n",
        ] { #expect(d.request(for: HTTPRequest("GET", far + path)) == nil, "\(path)") }
        let title = far + "/api/imdb/title/tt1"
        #expect(d.request(for: HTTPRequest("GET", title, headers: ["Authorization": "Bearer x"])) == nil)
        #expect(d.request(for: HTTPRequest("POST", title, body: Data())) == nil)
        #expect(d.request(for: HTTPRequest("GET", "https://elsewhere.test/api/imdb/title/tt1")) == nil)
        #expect(d.request(for: HTTPRequest("GET", "https://far.test.evil/api/imdb/title/tt1")) == nil)
    }

    @Test(arguments: [HTTPResponse(200, #"{"rating":9.3}"#), HTTPResponse(404, #" {"error":"not_found"}"#)])
    func itsJSONIsTheAnswer(_ said: HTTPResponse) async throws {
        let net = Net([near + "/api/imdb/title/tt1": said])
        let got = try await door().ask(HTTPRequest("GET", far + "/api/imdb/title/tt1"), net.send)
        #expect(got.status == said.status && net.asked.withLock { $0 } == [near + "/api/imdb/title/tt1"])
    }

    @Test(arguments: [HTTPResponse(404, "Not passed on"), HTTPResponse(503, "The service can't be reached"), HTTPResponse(200, ""), nil])
    func otherwiseTheServiceIsAskedAndTheNearOneRests(_ said: HTTPResponse?) async throws {
        let there = far + "/rank/manifest.json", here = near + "/rank/manifest.json", clock = Locked(0)
        let net = Net([there: HTTPResponse(200, "{}")].merging(said.map { [here: $0] } ?? [:]) { $1 }), d = door { clock.withLock { $0 } }
        for _ in 0..<2 { #expect(try await d.ask(HTTPRequest("GET", there), net.send).text == "{}") }
        #expect(net.asked.withLock { $0 } == [here, there, there])
        clock.withLock { $0 = 10 * 60_000 }
        _ = try await d.ask(HTTPRequest("GET", there), net.send)
        #expect(net.asked.withLock { $0 }.suffix(2) == [here, there])
    }

    @Test func withoutAConnectionTheNearOneIsNotBlamed() async {
        let net = Net([:]), d = door(), r = HTTPRequest("GET", far + "/rank/manifest.json")
        for _ in 0..<2 { await #expect(throws: Unreachable.self) { try await d.ask(r, net.send) } }
        #expect(net.asked.withLock { $0 }.count == 4)
    }
}
