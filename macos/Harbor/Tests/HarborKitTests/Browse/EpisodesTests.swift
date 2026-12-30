import Foundation
import Synchronization
import Testing
@testable import HarborKit

struct EpisodesTests {
    private let golden: JSON
    init() throws { golden = try fixture("episodes") }

    private static let base = "https://api4.thetvdb.com/v4"
    /// TheTVDB as the golden answers have it.
    private func tvdb(_ clock: TestClock = TestClock(), kept: Store = MemoryStore(), _ other: @escaping @Sendable (HTTPRequest) -> HTTPResponse? = { _ in nil }) -> (Tvdb, StubHTTP) {
        let answers = golden["answers"]!
        let http = StubHTTP { r in
            if let o = other(r) { return o }
            guard let a = answers[String(r.url.dropFirst(Self.base.count))] else { return HTTPResponse(404, "{}") }
            return HTTPResponse(200, JSON.object(["data": a]).serialized)
        }
        return (Tvdb(http: http, key: "key", service: "", kept: kept, clock: clock.read, pause: {}), http)
    }

    private static func plain(_ o: TvdbOrder?) -> [String] {
        o?.seasons.flatMap { s in ["\(s.number) \(s.name)"] + s.episodes.map { e in "\(e.id) \(e.season):\(e.episode) \(e.note.name ?? "-")|\(e.note.overview ?? "-")|\(e.note.still ?? "-")|\(e.note.aired ?? "-")|\(e.note.runtime ?? 0)" } } ?? []
    }

    private static func plain(_ o: JSON?) -> [String] {
        o?["seasons"]?.array?.flatMap { s in
            ["\(s["number"].looseInt!) \(s["name"]!.string!)"] + s["episodes"]!.array!.map { e in
                "\(e["id"].looseInt!) \(e["season"].looseInt!):\(e["episode"].looseInt!) \(e["name"].content ?? "-")|\(e["overview"].content ?? "-")|\(e["still"].content ?? "-")|\(e["aired"].content ?? "-")|\(e["runtime"].looseInt ?? 0)"
            }
        } ?? []
    }

    @Test func ordersAreBuiltAsTheCurrentAppBuildsThem() async throws {
        for g in golden["orders"]!.array! {
            let kind = TvdbOrder.Kind(rawValue: g["kind"]!.string!)!, lang = g["lang"]!.string!
            let (t, _) = tvdb()
            let got = await t.order("tt0000001", kind, language: lang)
            #expect(Self.plain(got) == Self.plain(g["order"]), "\(kind) \(lang)")
            if let got { #expect(Self.plain(await t.named(got, "tt0000001", language: lang)) == Self.plain(g["named"]), "\(kind) \(lang)") }
        }
        let (t, _) = tvdb()
        #expect(await t.kinds("tt0000002").map { "\($0.kind.rawValue) \($0.name)" } == golden["kinds"]!.array!.map { "\($0["value"]!.string!) \($0["label"]!.string!)" })
        #expect(await t.kinds("tt0000003").isEmpty)
        for l in golden["languages"]!.array! { #expect(Tvdb.language(l[0]!.string!) == l[1]!.string!) }
    }

    @Test func anOrderIsKeptOnDiskWithItsNames() async throws {
        let clock = TestClock(), kept = MemoryStore()
        let (a, _) = tvdb(clock, kept: kept)
        _ = await a.named(try #require(await a.order("tt0000001", .dvd, language: "eng")), "tt0000001", language: "eng")
        let (b, http) = tvdb(clock, kept: kept)
        let again = try #require(await b.order("tt0000001", .dvd, language: "eng"))
        #expect(again.seasons.map(\.name) == ["Box One", "Second Box"] && http.sent.map { $0.url.dropFirst(Self.base.count) } == ["/login", "/search/remoteid/tt0000001"])
        #expect(await b.named(again, "tt0000001", language: "eng") == again && http.sent.count == 2)
        clock.advance(4 * dayLength)
        _ = await b.order("tt0000001", .dvd, language: "eng")
        #expect(http.sent.count > 3)
    }

    @Test func anOldTokenIsRenewedOnceAndAPartOfAListIsNoList() async {
        let turned = Mutex(0)
        let (t, http) = tvdb { r in
            if r.url.hasSuffix("/login") { return nil }
            return turned.withLock { n in n += 1; return n == 1 ? HTTPResponse(401, "") : nil }
        }
        #expect(await t.kinds("tt0000001").count == 6)
        #expect(http.sent.filter { $0.url.hasSuffix("/login") }.count == 2 && http.sent.filter { $0.headers["Authorization"] == "Bearer t" }.count == http.sent.count - 2)
        let (closed, other) = tvdb { $0.url.hasSuffix("/login") ? HTTPResponse(401, "") : nil }
        #expect(await closed.order("tt0000001", .aired, language: "eng") == nil && other.sent.count == 1)
        let (half, _) = tvdb { r in
            guard r.url.contains("/episodes/default?") else { return nil }
            return r.url.hasSuffix("page=0") ? HTTPResponse(200, JSON.object(["data": ["episodes": .array((1...500).map { ["id": .number("\($0)"), "number": .number("\($0)"), "seasonNumber": 1] })]]).serialized) : HTTPResponse(500, "")
        }
        #expect(await half.order("tt0000001", .aired, language: "eng") == nil)
    }

    @Test func withoutAKeyHarborsServiceIsAsked() async {
        let answers = golden["answers"]!, base = "https://harbor.test"
        let http = StubHTTP { r in answers[String(r.url.dropFirst("\(base)/api/tvdb/v4".count))].map { HTTPResponse(200, JSON.object(["data": $0]).serialized) } ?? HTTPResponse(404, "{}") }
        let t = Tvdb(http: http, key: " ", service: base, kept: MemoryStore(), pause: {})
        #expect(await t.kinds("tt0000002").count == golden["kinds"]!.array!.count && !t.hasKey)
        #expect(http.sent.allSatisfy { $0.url.hasPrefix("\(base)/api/tvdb/v4/") && $0.headers["Authorization"] == nil })
    }

    @Test func anEntryHasItsPartOfTheShowAndTheRestOnItsOwn() async throws {
        let (t, _) = tvdb()
        let whole = try #require(await t.order("tt0000001", .aired, language: "eng")), second = try #require(whole.seasons.first { $0.number == 2 })
        let videos = (second.episodes.map { ($0.season, $0.episode) } + [(99, 1)]).enumerated().map { i, at in
            var v = Video(id: "kitsu:7:\(i + 1)", season: 1, episode: i + 1)
            v.aired = SeasonEpisode(season: at.0, episode: at.1)
            return v
        }
        let part = try #require(whole.of(videos, rest: "Extras"))
        #expect(part.seasons.map(\.number) == [2, TvdbOrder.rest] && part.seasons[0].episodes == second.episodes)
        #expect(part.seasons[1].name == "Extras" && part.seasons[1].episodes.map(\.episode) == [videos.count])
        #expect(whole.of([Video(id: "kitsu:7:1", season: 1, episode: 1)], rest: "Extras") == nil)
    }

    @Test func anAnimesEpisodeGoesByWhereItAired() throws {
        func video(_ json: String) throws -> Video { Video(json: try JSON(parsing: json).object!) }
        let v = try video(#"{"id":"kitsu:8671:1","season":1,"episode":1,"imdbSeason":2,"imdbEpisode":1}"#)
        #expect(v.key == "1:1" && v.place == SeasonEpisode(season: 2, episode: 1))
        #expect(try video(#"{"id":"kitsu:1:4","season":1,"episode":4}"#).place == nil)
        #expect(try video(#"{"id":"tt1:3:4","season":3,"episode":4}"#).place == SeasonEpisode(season: 3, episode: 4))
    }

    @Test func episodesAreFoundCountedDownToAndNamedAsInTheCurrentApp() {
        let videos = golden["videos"]!.array!.map { v in Video(id: v["id"]!.string!, title: v["title"]?.string, name: v["name"]?.string, season: v["season"].looseInt!, episode: v["episode"].looseInt!, overview: v["overview"]?.string) }
        for s in golden["searches"]!.array! { #expect(EpisodeRules.matching(videos, s["q"]!.string!).map(\.id) == s["ids"]!.array!.compactMap(\.string), "\(s["q"]!.string!)") }
        let now = golden["now"].looseInt!, clock = BrowseClock(now: { now }, zone: .gmt)
        for c in golden["countdowns"]!.array! {
            let l = c["left"]
            let want: EpisodeDates.Countdown? = l?["kind"]?.string == "days" ? .days(l!["days"].looseInt!) : l?["kind"]?.string == "time" ? .time(days: l!["days"].looseInt!, hours: l!["hours"].looseInt!, minutes: l!["minutes"].looseInt!) : nil
            #expect(EpisodeDates.countdown(c["value"]?.string, clock) == want, "\(c["value"]?.string ?? "nil")")
        }
        for n in golden["seasonNames"]!.array! where n["number"].looseInt! > 0 { #expect(EpisodeRules.isGenericSeason(n["name"]!.string!, n["number"].looseInt!) == n["generic"]!.bool!, "\(n["name"]!.string!)") }
        for w in golden["words"]!.array! { #expect(EpisodeWords.first(w["all"]!.array!.map(\.string)) == w["first"]?.string) }
    }

    @Test func aDayIsCountedHere() {
        let clock = BrowseClock(now: { 1_798_020_000_000 }, zone: TimeZone(secondsFromGMT: 3600 * 10)!) // 23 December 2026, 20:00 there
        #expect(clock.wall().date == "2026-12-23")
        #expect(EpisodeDates.away("2026-12-24", clock) == 1 && EpisodeDates.isUpcoming("2026-12-24", clock) && !EpisodeDates.isUpcoming("2026-12-23", clock))
        #expect(EpisodeDates.isNew("2026-12-20", clock) && !EpisodeDates.isNew("2026-12-19", clock) && !EpisodeDates.isNew("2026-12-24", clock) && !EpisodeDates.isNew(nil, clock))
    }

    @Test func aGenericNameGivesWayAndAnOwnCountStays() {
        let v = Video(id: "a", name: "Episode 3", season: 1, episode: 3)
        #expect(v.noted(EpisodeNote(name: "The Fall", overview: "o", still: "s", aired: "2020-01-01")).title == "The Fall" && v.noted(EpisodeNote(aired: "2020-01-01")).released == "2020-01-01T00:00:00.000Z")
        #expect(Video(id: "a", name: "The Fall", season: 1, episode: 3).noted(EpisodeNote(name: "Episode 3")).title == "The Fall")
        #expect(Video(id: "a", name: "Mine", season: 1, episode: 3, thumbnail: "t").noted(EpisodeNote(name: "Theirs", still: "s"), own: true).title == "Mine")
        #expect(Video(id: "a", name: "TBA", season: 1, episode: 3).noted(EpisodeNote(name: " ")).title == "TBA" && v.noted(nil) == v)
    }

    @Test func upToAnEpisodeMeansWhatIsOut() {
        func v(_ s: Int, _ e: Int, _ at: String? = "2020-01-01T00:00:00.000Z") -> Video { Video(id: "\(s):\(e)", season: s, episode: e, released: at) }
        let all = [v(0, 1), v(1, 2), v(1, 1, "2020-01-01T05:00:00.000Z"), v(1, 1), v(2, 1), v(2, 2, "2030-01-01T00:00:00.000Z"), v(2, 3)], now = ISODate.dateMs("2026-01-01")!
        func at(_ l: [SeasonEpisode]) -> [String] { l.map { "\($0.season):\($0.episode)" } }
        #expect(at(EpisodeRules.upTo(all[6], in: all, now: now, zone: .gmt)) == ["1:1", "1:2", "2:1", "2:3"])
        #expect(at(EpisodeRules.upTo(all[0], in: all, now: now, zone: .gmt)) == ["0:1"])
        #expect(EpisodeRules.random(all, now: now, zone: .gmt) { $0 - 1 }?.id == "2:3" && EpisodeRules.random([v(0, 1)], now: now, zone: .gmt) == nil)
        #expect(EpisodeRules.random([v(2, 2, "2030-01-01")], now: now, zone: .gmt)?.id == "2:2")
    }

    @Test func hiddenEpisodesStayWithTheirShowAndProfile() {
        let s = MemoryStore(), a = HiddenEpisodes(s, profile: "p"), v = Video(id: "x", season: 1, episode: 2)
        a.set("tt1", v, true); a.set("tt2", v, true); a.set("tt1", v, true)
        #expect(a.of("tt1") == ["1:2"] && HiddenEpisodes(s, profile: "q").of("tt1").isEmpty && s.string("harbor.hiddenepisodes.v1.p") == #"["tt2|1|2","tt1|1|2"]"#)
        a.set("tt1", v, false)
        #expect(a.of("tt1").isEmpty && a.of("tt2") == ["1:2"])
    }

    // MARK: TMDB and the scores

    private func book(_ language: String = "", stories: Bool = true, _ answer: @escaping @Sendable (String) -> String?) -> (EpisodeBook, StubHTTP) {
        let http = StubHTTP { r in answer(r.url).map { HTTPResponse(200, $0) } ?? HTTPResponse(404, "{}") }
        var o = BrowseOptions(); o.language = language; o.translateOverviews = stories
        let clock = BrowseClock(now: { testNoon }, zone: .gmt)
        return (EpisodeBook(tmdb: TmdbBrowse(http: http, key: "k", options: o, clock: clock, sleep: noWait), http: http, service: "https://harbor.test", clock: clock), http)
    }

    @Test func aSeasonIsAskedOnceAndInTwoLanguagesWhereWanted() async {
        let (b, http) = book("fr-FR", stories: false) { u in
            u.contains("language=fr-FR") ? #"{"episodes":[{"episode_number":1,"name":"Un","overview":"Une histoire","runtime":0,"vote_average":7.5,"still_path":"/a.jpg"}]}"# : #"{"episodes":[{"episode_number":1,"name":"One","overview":"A story"}]}"#
        }
        let s = await b.season("9", 1)
        #expect(s[1]?.name == "Un" && s[1]?.overview == "A story" && s[1]?.runtime == nil && s[1]?.vote == 7.5 && s[1]?.still == "https://image.tmdb.org/t/p/w780/a.jpg")
        _ = await b.season("9", 1)
        #expect(http.sent.count == 2)
        let (j, _) = book("fr-FR") { u in u.contains("language=fr-FR") ? #"{"episodes":[{"episode_number":1,"name":"始まり"}]}"# : #"{"episodes":[{"episode_number":1,"name":"The Beginning"}]}"# }
        #expect(await j.season("9", 1)[1]?.name == "The Beginning")
    }

    @Test func omdbsScoreGoesOverHarborsOwn() async {
        let (b, http) = book { u in
            u.contains("/api/imdb/episodes/tt7") ? #"{"ratings":{"1:1":8.1,"1:2":7,"1:3":0}}"# : u.contains("omdbapi") ? #"{"Response":"True","Episodes":[{"Episode":"2","imdbRating":"9.4"},{"Episode":"3","imdbRating":"N/A"}]}"# : nil
        }
        #expect(await b.scores(imdb: "tt7", season: 1, omdbKey: "o&k") == ["1:1": 8.1, "1:2": 9.4])
        #expect(http.sent.contains { $0.url == "https://www.omdbapi.com/?i=tt7&Season=1&apikey=o%26k" })
        _ = await b.scores(imdb: "tt7", season: 1, omdbKey: "o&k")
        #expect(http.sent.count == 2)
        #expect(await b.scores(imdb: "tt7", season: 2, omdbKey: " ") == ["1:1": 8.1, "1:2": 7] && http.sent.count == 2)
        #expect(await b.scores(imdb: "tmdb:7", season: 1, omdbKey: nil).isEmpty && http.sent.count == 2)
    }

    @Test func theLargestDivisionByStoryIsTheArcs() async {
        let (b, http) = book { u in
            u.contains("tv/9/episode_groups") ? #"{"results":[{"id":"a","type":2,"group_count":90},{"id":"b","type":5,"group_count":2},{"id":"c","type":5,"group_count":8}]}"#
                : u.contains("episode_group/c") ? #"{"groups":[{"id":"y","name":"Second","order":2,"episodes":[{"season_number":1,"episode_number":2}]},{"id":"x","name":"First","order":1,"episodes":[{"season_number":1,"episode_number":1}]},{"id":"z","name":"None","order":3,"episodes":[]}]}"# : #"{"results":[]}"#
        }
        #expect(await b.arcs("9").map(\.name) == ["First", "Second"])
        _ = await b.arcs("9")
        #expect(await b.arcs("8").isEmpty && http.sent.count == 3)
    }

    @Test func anEpisodesPageHasItsPeopleAndStills() async throws {
        let (b, _) = book { u in
            u.contains("/season/2/episode/4") ? #"{"name":"E","overview":"o","still_path":"/s.jpg","runtime":50,"external_ids":{"imdb_id":"tt99"},"credits":{"cast":[{"id":1,"name":"A","order":3},{"id":2,"name":"B","order":1}],"guest_stars":[{"id":1,"name":"A","order":0},{"id":3,"name":"C","character":"c","profile_path":"/c.jpg","order":2}]},"images":{"stills":[{"file_path":"/1.jpg"},{"file_path":"/2.jpg"}]}}"# : nil
        }
        let p = try #require(await b.page("9", SeasonEpisode(season: 2, episode: 4)))
        #expect(p.imdb == "tt99" && p.people.map(\.name) == ["A", "B", "C"] && p.people[2].character == "c" && p.stills.count == 2 && p.note.runtime == 50 && p.note.still == "https://image.tmdb.org/t/p/original/s.jpg")
        #expect(await b.page("9", SeasonEpisode(season: 9, episode: 9)) == nil)
    }

    // MARK: Reviews

    private static func said(_ id: String, _ stars: Int?, more: String? = nil) -> String {
        #"{"data":{"title":{"reviews":{"pageInfo":{"hasNextPage":\#(more != nil),"endCursor":"\#(more ?? "")"},"edges":[{"node":{"id":"\#(id)","author":{"nickName":"n"},"authorRating":\#(stars.map(String.init) ?? "null"),"summary":{"originalText":"T"},"text":{"originalText":{"plainText":"Some words"}},"submissionDate":"2024-01-01","helpfulness":{"upVotes":3},"spoiler":true}}]}}}}"#
    }
    private static func text(_ r: HTTPRequest) -> String { String(decoding: r.body ?? Data(), as: UTF8.self) }
    private static let trakt = #"[{"id":9,"comment":"Good","spoiler":false,"likes":4,"created_at":"2024-01-02T00:00:00.000Z","user_stats":{"rating":7},"user":{"username":"u","ids":{"slug":"u"}}}]"#

    @Test func reviewsComeFromBothAndGoOn() async throws {
        let (l, _, there) = await TrackerListsTests().lists([]) { _ in (200, Self.trakt) }
        let at = SeasonEpisode(season: 1, episode: 3)
        let http = StubHTTP { r in
            let q = Self.text(r)
            if q.contains("includeSeasons") { return HTTPResponse(200, #"{"data":{"title":{"episodes":{"episodes":{"pageInfo":{"hasNextPage":false},"edges":[{"node":{"id":"tt30","series":{"displayableEpisodeNumber":{"episodeNumber":{"text":"3"}}}}}]}}}}}"#) }
            return HTTPResponse(200, q.contains("after:") ? Self.said("rw2", nil) : Self.said("rw1", 9, more: "ab+/="))
        }
        let r = try #require(EpisodeReviews(http, trakt: l.traktComments(TrackedIds(imdb: "tt2", tmdb: 6, isMovie: false, isAnime: false), episode: at), show: "tt2", at: at))
        let a = await r.first(.highest)
        #expect(a.reviews.map(\.id) == ["imdb:rw1", "trakt:9"] && a.more == [.imdb] && a.failed.isEmpty && EpisodeReviews.average(a.reviews) == 8)
        #expect(there.sent.last?.url == "https://api.trakt.tv/shows/tt2/seasons/1/episodes/3/comments/highest?extended=images&page=1&limit=25")
        #expect(a.reviews[0].at == 1_704_067_200_000 && a.reviews[0].spoiler && a.reviews[0].link == "https://www.imdb.com/review/rw1/")
        let b = await r.next()
        #expect(b.reviews.map(\.id) == ["imdb:rw2"] && b.more.isEmpty && http.sent.count == 3 && there.sent.count == 1)
        #expect(await r.first(.longest).reviews.map(\.id) == ["imdb:rw1", "trakt:9", "imdb:rw2"] && http.sent.count == 5)
    }

    @Test func oneSideFailingLeavesTheOther() async throws {
        let at = SeasonEpisode(season: 1, episode: 3)
        let r = try #require(EpisodeReviews(StubHTTP { _ in HTTPResponse(500, "") }, trakt: nil, show: "tt2", at: at, episode: "tt30"))
        let a = await r.first(.liked)
        #expect(a.failed == [.imdb] && a.reviews.isEmpty)
        #expect(EpisodeReviews(StubHTTP { _ in throw Unreachable() }, trakt: nil, show: "tt2\"", at: at) == nil)
    }
}
