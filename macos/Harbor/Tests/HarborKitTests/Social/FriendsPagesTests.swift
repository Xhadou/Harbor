import Foundation
import Testing
@testable import HarborKit

/// What is made of what other people wrote, against the released app (scripts/native-friends-goldens.mjs).
struct FriendsPagesTests {
    @Test func addressesAreReadAsTheReleasedAppReadsThem() throws {
        let f = try fixture("friends-pages")
        for p in f["youtube"]!.array! { #expect(AboutEmbed.youtubeId(p[0]!.string!) == p[1]?.string, "\(p[0]!)") }
        for p in f["spotify"]!.array! { #expect(AboutEmbed.spotifyPlace(p[0]!.string!).map { "\($0.type)/\($0.id)" } == p[1]?.string, "\(p[0]!)") }
        for p in f["links"]!.array! {
            switch LinkOut.read(p[0]!.string!) {
            case .success(let l): #expect(l.host == p[1]?[0]?.string && l.staysInHarbor == p[1]?[1]?.bool, "\(p[0]!)")
            case .failure(let why): #expect(["notAnAddress": "invalid-url", "unsupported": "unsupported-protocol", "credentials": "embedded-credentials"]["\(why)"] == p[1]?.string, "\(p[0]!)")
            }
        }
        for p in f["titles"]!.array! { #expect(Browsing.friendTitle(p[0]?.string, kind: p[1]?.string) == p[2]?.string, "\(p[0]!)") }
        for p in f["abouts"]!.array! {
            let shown = MarkedText(p[0]!.string!).blocks.compactMap { b -> String? in
                guard case .embed(let e, _) = b else { return nil }
                return switch e { case .picture: "picture"; case .video: "video"; case .youtube: "youtube"; case .spotify: "spotify"; case .title: "title" }
            }
            #expect(shown == p[1]!.array!.compactMap(\.string), "\(p[0]!)")
        }
    }

    @Test func wordsAndPicturesTakeTurns() {
        let t = MarkedText("Hello\n[img]https://a.test/p.png[/img]\n\n[b]bye[/b]")
        guard case .words(let a) = t.blocks[0], case .embed(let e, _) = t.blocks[1], case .words(let b) = t.blocks[2] else { Issue.record("not in turns"); return }
        #expect(a.map(\.text) == ["Hello"] && e == .picture("https://a.test/p.png") && b.map(\.text).joined() == "bye" && b.last?.bold == true)
        // One that can't be shown is read as it was written; one inside an address leads there.
        #expect(MarkedText("[img]http://a.test/p.png[/img]").runs.map(\.text) == ["http://a.test/p.png"])
        guard case .embed(_, let link) = MarkedText("[url=https://b.test][img]https://a.test/p.png[/img][/url]").blocks[0] else { Issue.record("no picture"); return }
        #expect(link == "https://b.test")
        #expect(!MarkedText("[youtube]dQw4w9WgXcQ[/youtube]").isEmpty)
    }

    @Test func addressesInAStatusCanBePressed() {
        let p = LinkOut.parts("see www.a.test/x, or (https://b.test).")
        #expect(p.map(\.text) == ["see ", "www.a.test/x,", " or (", "https://b.test)."])
        #expect(p.map(\.link) == [nil, "https://www.a.test/x", nil, "https://b.test"])
        #expect(LinkOut.parts("nothing").map(\.link) == [nil])
    }

    @Test func theButtonOffersTheOtherWayToo() throws {
        let safe = try LinkOut.read("https://a.test").get(), plain = try LinkOut.read("http://a.test").get()
        #expect(safe.ways(.browser) == (.browser, .harbor) && safe.ways(.harbor) == (.harbor, .browser))
        #expect(plain.ways(.harbor).main == .browser && plain.ways(.harbor).other == nil)
    }

    @Test func marksGoRoundWhatIsSelected() {
        let s = "one two", r = s.range(of: "two")!
        #expect(AboutMark.bold.put(into: s, r, stand: "", most: 500).text == "one [b]two[/b]")
        let none = s.endIndex..<s.endIndex
        #expect(AboutMark.link.put(into: s, none, stand: "link text", most: 500).text == "one two[url=https://]link text[/url]")
        let cut = AboutMark.bold.put(into: s, none, stand: "", most: 9)
        #expect(cut.text == "one two[b" && cut.caret == cut.text.endIndex)
        #expect(AboutMark.insert("[img]x[/img]", into: "a", at: "a".endIndex, most: 500).text == "a\n[img]x[/img]\n")
        #expect(AboutMark.picture.built("http://a.test/p.png") == nil && AboutMark.youtube.built("https://youtube.com/shorts/dQw4w9WgXcQ") == "[youtube]https://youtu.be/dQw4w9WgXcQ[/youtube]")
        #expect(AboutMark.spotify.built("spotify:track:abc") == "[spotify]https://open.spotify.com/track/abc[/spotify]")
    }

    @Test func timeAgoIsRoundedDown() {
        func at(_ s: Int) -> String { let t = timeAgo(0, now: s * 1000); return t.words.replacingOccurrences(of: "{n}", with: "\(t.n)") }
        #expect([0, 59, 60, 3599, 3600, 86_399, 86_400, 86_400 * 29, 86_400 * 30, 86_400 * 359, 86_400 * 360].map(at)
            == ["just now", "just now", "1m ago", "59m ago", "1h ago", "23h ago", "1d ago", "29d ago", "1mo ago", "11mo ago", "1y ago"])
    }

    @Test func aFriendsTitleIsReadInThisViewersLanguage() async {
        let http = StubHTTP { r in
            let u = r.url
            if u.contains("/find/tt1") { return HTTPResponse(status: 200, body: Data(#"{"movie_results":[],"tv_results":[{"id":7}]}"#.utf8)) }
            return HTTPResponse(status: 200, body: Data(#"{"name":"千と","original_name":"千と","original_language":"ja","poster_path":"/own.jpg","translations":{"translations":[{"iso_639_1":"en","data":{"name":"Spirited"}}]},"images":{"posters":[{"iso_639_1":"en","file_path":"/en.jpg"},{"iso_639_1":"de","file_path":"/de.jpg"}]}}"#.utf8))
        }
        func ask(_ settings: JSON.Object) async -> Browsing.FriendTitle? { await Browsing(profile: nil, settings: settings, tmdbKey: "k", http: http).friendTitle("tt1") }
        let german = await ask(["tmdbLanguage": "de-DE", "tmdbImageLangs": ["de"]])
        #expect(german?.name == "Spirited" && german?.poster?.hasSuffix("/w342/de.jpg") == true)
        #expect(await ask(["tmdbLanguage": "de-DE", "translateTitles": false])?.name == "千と")
        #expect(http.sent.contains { $0.url.contains("/tv/7") })
        #expect(await Browsing(profile: nil, settings: nil, tmdbKey: nil, http: http).friendTitle("tt1") == nil)
    }

    @Test func aBadgeSaysWhichAndHasItsPicture() throws {
        let n = try #require(AccountNotice(["id": "1", "type": "badge-earned", "data": ["name": "Donator"], "createdAt": 1000]))
        #expect(n.kind == .badge && n.badge == "Donator" && n.picture(api: "https://h.test") == "https://h.test/themes/api/images/badges/donator.webp")
        #expect(try #require(AccountNotice(["id": "2", "type": "badge-received", "data": ["name": "New", "icon": "file:///x"]])).picture(api: "https://h.test") == nil)
        #expect(try #require(AccountNotice(["id": "3", "type": "system", "title": "Hi"])).picture(api: "https://h.test") == nil)
    }
}
