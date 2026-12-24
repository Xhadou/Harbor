import Foundation
import Testing
@testable import HarborKit

struct ChannelTitleTests {
    /// Computed by the released app's extractTitleFromChannelName.
    @Test func namesAreReadAsTheReleasedAppReadsThem() {
        let theirs: [(String, String?, Bool)] = [
            ("US: Seinfeld 24/7 HD", "seinfeld", false), ("24/7 | The Office", "the office", false), ("UK | Doctor Who S05E02 1080p", "doctor who", true), ("Movies - The Matrix", "the matrix", false), ("BBC News", nil, false),
            ("ESPN Sports", nil, false), ("FR: TF1 FHD", "tf1", false), ("NL - Breaking Bad 24/7 [4K]", "breaking bad []", false), ("HBO", "hbo", false), ("The Simpsons Live", nil, false), ("Family Guy TV Channel", "family guy", false),
            ("AB", nil, false), ("24/7 Friends S03", "friends", false), ("Pluto TV Gameshow", nil, false), ("CA:Corner Gas", "corner gas", false), ("A - B", "a - b", false),
        ]
        for (name, words, series) in theirs {
            let q = ChannelTitle.query(name)
            #expect(q?.words == words && (q?.series ?? false) == series, "\(name)")
        }
    }

    @Test func onlyTheVeryNameOfATitleCounts() async {
        func channel(_ name: String, _ group: String? = nil) -> LiveChannel { LiveChannel(id: name, name: name, group: group, url: "https://a.test/\(name.count)") }
        let http = StubHTTP { r in
            HTTPResponse(200, r.url.contains("/catalog/movie/") ? #"{"metas":[{"id":"tt2","type":"movie","name":"The Matrix"}]}"# : #"{"metas":[{"id":"tt0","type":"series","name":"The Office Party"},{"id":"tt1","type":"series","name":"The Office"}]}"#)
        }
        #expect(await ChannelTitle.find(channel("24/7 | The Office"), http)?.id == "tt1")
        #expect(await ChannelTitle.find(channel("Movies - The Matrix"), http)?.id == "tt2")
        #expect(await ChannelTitle.find(channel("24/7 | Nobody Knows It"), http) == nil)
        let asked = http.sent.count
        // A station, a short single word, and a sports group are not asked about at all.
        for c in [channel("Disney Movies"), channel("HBO"), channel("24/7 | The Office", "Sports")] { #expect(await ChannelTitle.find(c, http) == nil) }
        #expect(http.sent.count == asked)
    }
}
