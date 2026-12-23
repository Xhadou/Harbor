import Foundation
import Testing
@testable import HarborKit

struct ContentAdvisoryTests {
    @Test func readsReviewsAsTheReleasedAppDoes() throws {
        let f = try fixture("content-advisory")
        for c in try #require(f["slugs"]?.array) {
            #expect(ContentAdvisory.slugs(c["title"]?.string ?? "", year: c["year"]?.string) == c["slugs"]?.array?.compactMap(\.string))
        }
        for c in try #require(f["pages"]?.array) {
            let html = c["html"]?.string ?? "", got = ContentAdvisory.parse(html), want = c["advisory"]?.object
            #expect((got == nil) == (want == nil), "\(html)")
            guard let got, let want else { continue }
            #expect(got.badge == want.string("badge"), "\(html)")
            #expect(got.items.map(\.severity.label) == want["severities"]?.array?.compactMap(\.string), "\(html)")
        }
    }

    @Test func listsTheWorstFirst() {
        let a = ContentAdvisory(items: [.init(.violence, .mild), .init(.sex, .none), .init(.profanity, .severe), .init(.substances, .mild)], badge: nil)
        #expect(a.shown.map(\.kind) == [.profanity, .violence, .substances])
        #expect(ContentAdvisory(items: [.init(.sex, .none)], badge: nil).isEmpty)
        #expect(!ContentAdvisory(items: [], badge: "13+").isEmpty)
    }

    @Test func looksUnderTheEnglishNameAndOnlyOnce() async {
        let http = StubHTTP { r in
            if r.url.hasSuffix("/meta/series/tt1.json") { return HTTPResponse(404, "") }
            if r.url.hasSuffix("/meta/movie/tt1.json") { return HTTPResponse(200, #"{"meta":{"id":"tt1","type":"movie","name":"The Film","releaseInfo":"2020"}}"#) }
            if r.url.hasSuffix("/movie-reviews/the-film-2020") { return HTTPResponse(200, String(repeating: " ", count: 60) + #""csm_age_rating":"10""#) }
            return HTTPResponse(404, "")
        }
        let desk = Advisories(http: http)
        #expect(await desk.of(imdb: "tt1:1:2")?.badge == "10+")
        let asked = http.sent.count
        #expect(await desk.of(imdb: "tt1")?.badge == "10+")
        #expect(http.sent.count == asked)
        #expect(await desk.of(imdb: "kitsu:1") == nil)
    }
}
