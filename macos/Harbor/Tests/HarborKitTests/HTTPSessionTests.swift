import Foundation
import Testing
@testable import HarborKit

struct HTTPSessionTests {
    private let account = HTTPRequest("GET", "https://api.strem.io/api/x")

    /// So a connection one client opened serves the next.
    @Test func clientsShareOneSession() {
        #expect(URLSessionHTTP().session(for: account) === URLSessionHTTP().session(for: account))
    }

    @Test func onlyWhatAnybodyMayAskForIsWrittenToDisk() {
        func written(_ url: String, _ method: String = "GET", headers: [String: String] = [:], patience: Double? = nil) -> Bool {
            var r = HTTPRequest(method, url, headers: headers)
            r.patience = patience
            return (URLSessionHTTP().session(for: r).configuration.urlCache?.diskCapacity ?? 0) > 0
        }
        #expect(written("https://v3-cinemeta.strem.io/meta/movie/tt1.json"))
        #expect(written("\(harborTitles)/titles/meta/movie/tt1.json"))
        #expect(written("\(harborService)/titles/catalog/movie/top.json"))
        #expect(!written("\(harborService)/sync/v1/state"))
        #expect(!written("https://v3-cinemeta.strem.io/catalog/movie/top/search=heat.json"))
        #expect(!written("https://v3-cinemeta.strem.io/catalog/series/last-videos/lastVideosIds=tt1,tt2.json"))
        #expect(!written("https://v3-cinemeta.strem.io/meta/movie/tt1.json", "POST"))
        #expect(!written("https://v3-cinemeta.strem.io/meta/movie/tt1.json", headers: ["authorization": "x"]))
        #expect(!written("https://v3-cinemeta.strem.io/meta/movie/tt1.json", patience: 90))
        #expect(!written("https://api.themoviedb.org/3/movie/550?api_key=k"))
        #expect(!written("https://addon.example/key/stream/movie/tt1.json"))
        #expect(!written("https://api.strem.io/api/login", "POST"))
        #expect(CountedSession.shared.configuration.urlCache?.diskCapacity == 0)
    }
}
