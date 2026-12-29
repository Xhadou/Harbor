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

    private func channel(_ name: String, _ group: String? = nil) -> LiveChannel { LiveChannel(id: name, name: name, group: group, url: "https://a.test/\(name.count)") }
    private static func answer(_ r: HTTPRequest) -> HTTPResponse {
        if r.url.contains("/meta/movie/") { return HTTPResponse(200, #"{"meta":{"id":"tt2","type":"movie","name":"The Matrix"}}"#) }
        if r.url.contains("/meta/") { return HTTPResponse(200, #"{"meta":{"id":"tt1","type":"series","name":"The Office","poster":"https://p.test/1","background":"https://b.test/1"}}"#) }
        return HTTPResponse(200, r.url.contains("/catalog/movie/") ? #"{"metas":[{"id":"tt2","type":"movie","name":"The Matrix","poster":"https://p.test/2"}]}"# : #"{"metas":[{"id":"tt0","type":"series","name":"The Office Party"},{"id":"tt1","type":"series","name":"The Office"}]}"#)
    }

    @Test func onlyTheVeryNameOfATitleCounts() async throws {
        let http = StubHTTP(Self.answer), book = LiveTitles(http: http, file: nil)
        let office = await book.title(try #require(LiveTitles.key(channel("24/7 | The Office"), programme: nil)))
        #expect(office?.id == "tt1" && office?.picture == "https://b.test/1")
        #expect(await book.title(try #require(LiveTitles.key(channel("Channel 4"), programme: "The Matrix")))?.id == "tt2")
        #expect(await book.title(try #require(LiveTitles.key(channel("24/7 | Nobody Knows It"), programme: nil))) == nil)
        // A station, a short single word, and a sports group are not asked about at all.
        for c in [channel("Disney Movies"), channel("HBO"), channel("24/7 | The Office", "Sports")] { #expect(LiveTitles.key(c, programme: nil) == nil) }
        #expect(LiveTitles.key(channel("BBC One"), programme: "BBC News at Six") == nil)
    }

    @Test func aNameIsAskedAboutOnceAWeek() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "titles-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let http = StubHTTP(Self.answer), book = LiveTitles(http: http, file: file, clock: { 1000 })
        async let a = book.title("the office")
        async let b = book.title("the office")
        #expect(await a == b)
        _ = await book.title("nobody knows it")
        let asked = http.sent.count
        #expect(asked == 4)
        _ = await book.title("the office"); _ = await book.title("nobody knows it")
        await book.save()
        #expect(await LiveTitles(http: http, file: file, clock: { 2000 }).title("the office")?.id == "tt1")
        #expect(http.sent.count == asked)
        _ = await LiveTitles(http: http, file: file, clock: { 1001 + LiveTitles.week }).title("the office")
        #expect(http.sent.count > asked)
    }

    /// Nothing that answered says nothing about the title.
    @Test func noAnswerIsAskedAgain() async {
        let http = StubHTTP { _ in HTTPResponse(503, "") }, book = LiveTitles(http: http, file: nil)
        #expect(await book.title("the office") == nil)
        let asked = http.sent.count
        _ = await book.title("the office")
        #expect(http.sent.count == asked * 2)
    }
}

struct ProgrammeFactsTests {
    @Test func whatTheStationWroteAroundATitleGoes() {
        for (raw, words, year) in [("LIVE: Match Point (2005)", "Match Point", 2005), ("New: The Bear [HD]", "The Bear", nil), ("Planet Earth, Part 3", "Planet Earth", nil), ("Dune [S01E02]", "Dune", nil), ("1917", "1917", nil), ("Blade Runner 2049", "Blade Runner 2049", nil)] as [(String, String, Int?)] {
            let q = ProgrammeFacts.query(raw)
            #expect(q.words == words && q.year == year, "\(raw)")
        }
        for no in ["News", "BBC News at Six", "Paid Programming", "24", "US| Movies", "TBA", "123"] { #expect(!ProgrammeFacts.isWorth(ProgrammeFacts.query(no).words), "\(no)") }
        #expect(ProgrammeFacts.isWorth("Newsies"))
    }

    @Test func aShowIsLookedForBeforeAFilm() async throws {
        let http = StubHTTP { r in
            if r.url.contains("search/tv") { return HTTPResponse(200, r.url.contains("Bear") ? #"{"results":[{"id":1,"name":"Bear Grylls"},{"id":7,"name":"The Bear"}]}"# : #"{"results":[]}"#) }
            if r.url.contains("search/movie") { return HTTPResponse(200, #"{"results":[{"id":9,"title":"Match Point"}]}"#) }
            if r.url.contains("tv/7") { return HTTPResponse(200, #"{"name":"The Bear","first_air_date":"2022-06-23","vote_average":8.2,"poster_path":"/b.jpg","episode_run_time":[30],"genres":[{"name":"Drama"}],"credits":{"cast":[{"name":"B","order":1},{"name":"A","order":0,"profile_path":"/a.jpg"}],"crew":[{"name":"D","job":"Director"},{"name":"D","job":"Director"},{"name":"W","job":"Writer"}]}}"#) }
            return HTTPResponse(200, #"{"title":"Match Point","release_date":"2005-10-26","runtime":124}"#)
        }
        let t = TmdbBrowse(http: http, key: "k")
        let bear = try #require(try await t.programme("New: The Bear"))
        #expect(bear.name == "The Bear" && bear.year == "2022" && bear.minutes == 30 && bear.cast.map(\.name) == ["A", "B"] && bear.directors == ["D"] && bear.genres == ["Drama"])
        #expect(try await t.programme("Match Point (2005)")?.minutes == 124)
        #expect(http.sent.contains { $0.url.contains("search/movie") && $0.url.contains("year=2005") })
        let asked = http.sent.count
        #expect(try await t.programme("News") == nil)
        #expect(http.sent.count == asked)
    }
}

struct WebPageChannelTests {
    @Test func onlyAPageToWatchOnIsHandedOver() {
        for yes in ["https://www.youtube.com/watch?v=abc", "https://youtu.be/abc", "https://twitch.tv/somebody"] { #expect(WebPageChannel.isPage(yes), "\(yes)") }
        for no in ["http://host/live/u/p/1.ts", "https://cdn.twitch.tv/a/index.m3u8", "https://notyoutube.com/x", "rtmp://youtube.com/x", ""] { #expect(!WebPageChannel.isPage(no), "\(no)") }
        #expect(WebPageChannel.tool { $0.hasPrefix("/usr/local") } == "/usr/local/bin/yt-dlp")
        #expect(WebPageChannel.tool { _ in false } == nil)
    }
}
