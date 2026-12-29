import Foundation
import Testing
@testable import HarborKit

struct PastedLinkTests {
    private let hex = "0123456789abcdef0123456789abcdef01234567"

    @Test func knowsAMagnetAndAHashInBothSpellings() {
        let long = "magnet:?xt=urn:btih:\(hex.uppercased())&dn=Dune.2021.1080p.WEB-DL.mkv&tr=udp%3A%2F%2Ftracker.example%3A80&tr=https://two.example/a"
        guard case .magnet(let m?)? = PastedLink("  \(long)\n") else { Issue.record("no magnet"); return }
        #expect(m.infoHash == hex && m.name == "Dune.2021.1080p.WEB-DL.mkv" && m.trackers == ["udp://tracker.example:80", "https://two.example/a"])
        #expect(PastedLink(hex.uppercased()) == .magnet(MagnetLink(infoHash: hex)))
        // The same twenty bytes in letters.
        #expect(MagnetLink.hash("AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH") == hex)
        #expect(MagnetLink.hash("aerukz4jvpg66ajdivtytk6n54asgrlh") == hex)
        #expect(PastedLink("magnet:?xt=urn:btih:AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH") == .magnet(MagnetLink(infoHash: hex)))
        #expect(PastedLink("magnet:?dn=nothing") == .magnet(nil) && PastedLink("MAGNET:") == .magnet(nil))
        #expect(PastedLink("dune") == nil && PastedLink("") == nil && PastedLink(String(hex.dropLast())) == nil)
    }

    @Test func knowsAVideosAddress() {
        let a = "https://films.example/a/The%20Film.mkv?token=1#t"
        #expect(PastedLink(a) == .video(a) && PastedLink.fileName(a) == "The Film.mkv")
        #expect(PastedLink("HTTP://films.example/x.M3U8") != nil)
        #expect(PastedLink("https://films.example/page.html") == nil && PastedLink("https://films.mp4") == nil && PastedLink("ftp://a.example/x.mp4") == nil && PastedLink("x.mp4") == nil)
        #expect(PastedLink.fileName("https://films.example/") == nil)
    }

    @Test func goesByAnIdThatSaysNothingOfTheLink() {
        let a = PastedLink("https://films.example/a/one.mkv?token=secret")!, b = PastedLink("https://films.example/a/one.mkv?token=other")!
        #expect(PastedLink.isOwnId(a.ownId) && a.ownId.count == 39 && a.ownId != b.ownId && a.ownId == PastedLink("https://films.example/a/one.mkv?token=secret")?.ownId)
        #expect(!a.ownId.contains("films") && !PastedLink(hex)!.ownId.contains(hex) && !PastedLink.isOwnId("tt1") && !PastedLink.isOwnId("local:x"))
    }

    @Test func readsTheReleasesName() {
        func link(_ n: String?) -> MagnetLink { MagnetLink(infoHash: hex, name: n) }
        let film = link("Dune.2021.1080p.WEB-DL.x264-GRP").reading
        #expect(film?.title == "Dune" && film?.year == 2021 && film?.resolution == "1080p" && film?.season == nil)
        let show = link("The.Show.S02E05.720p.mkv").reading
        #expect(show?.title == "The Show" && show?.season == 2 && show?.episode == 5)
        #expect(link(nil).reading == nil && link(nil).plainName == nil)
        #expect(link("[Group] Some_Name.mkv").plainName == "Some Name")
        #expect(link(String(repeating: "a", count: 90)).plainName?.count == 68)
    }

    @Test func becomesASourceTheEngineOpens() {
        let s = MagnetLink(infoHash: hex, name: "x", trackers: ["udp://t.example:1"]).stream(file: .init(index: 3, path: "Pack/Two.mkv", length: 9))
        let t = TorrentSource(s)
        #expect(t?.infoHash == hex && t?.fileIdx == 3 && t?.trackers == ["udp://t.example:1"] && s.behaviorHints?.filename == "Two.mkv")
        #expect(TorrentSource.videos([.init(index: 0, path: "a.nfo", length: 99), .init(index: 1, path: "a.mkv", length: 5), .init(index: 2, path: "b.mp4", length: 8)]).map(\.index) == [2, 1])
    }

    @Test func findsTheTitleItBelongsTo() async {
        let list = [meta("tt1", "Dune Drifter", year: "2020"), meta("tt2", "Dune", year: "1984"), meta("tt3", "Dune", year: "2021")]
        #expect(magnetBest(list, "Dune", 2021)?.id == "tt3" && magnetBest(list, "Dune", nil)?.id == "tt2" && magnetBest(list, "Arrival", nil) == nil && magnetBest(list, "!", nil) == nil)
        let http = web { a in
            guard a.host.contains("cinemeta") || a.host.contains("strem.io") else { return nil }
            let series = a.path.contains("/series/")
            return ["metas": [["id": .string(series ? "tt9" : "tt8"), "type": .string(series ? "series" : "movie"), "name": "The Show", "poster": "p"]]]
        }
        let hit = await browsing(http).title(of: MagnetLink(infoHash: hex, name: "The.Show.S02E05.720p"))
        #expect(hit?.meta.id == "tt9" && hit?.season == 2 && hit?.episode == 5)
        let pack = await browsing(http).title(of: MagnetLink(infoHash: hex, name: "The.Show.S02.1080p"))
        #expect(pack?.meta.id == "tt9" && pack?.season == 2 && pack?.episode == nil, "a whole season is a show's")
        #expect(await browsing(http).title(of: MagnetLink(infoHash: hex)) == nil)
        #expect(MagnetLink.episode(ofFile: "Pack/S01E02.mkv") == (1, 2) && MagnetLink.episode(ofFile: "Season 01/Episode 02.mkv").episode == 2)
    }
}

struct SearchExtrasTests {
    private func person(_ name: String, _ photo: Bool = true) -> PersonHit {
        PersonHit(["id": 5, "name": .string(name), "profile_path": photo ? "/a.jpg" : .null])!
    }

    @Test func aPersonIsMeantByTheirNameOrItsBeginning() {
        #expect([person("Tom Hanks")].named("tom h")?.name == "Tom Hanks" && [person("Zendaya")].named("Zendaya Coleman") != nil)
        #expect([person("Tom Hanks")].named("to") == nil && [person("Tom Hanks")].named("hanks") == nil && [person("Tom Hanks", false)].named("tom hanks") == nil)
        #expect([person("Ann Lee"), person("Tom Hanks")].named("tom hanks") == nil, "only the first")
    }

    @Test func aTitleIsPartOfTheSeriesWhoseWordsItHolds() {
        let l = [SeriesHit(id: 1, name: "The Saga", art: nil), SeriesHit(id: 2, name: "The Dark Knight Collection", art: nil)]
        #expect(l.holding("The Dark Knight Rises")?.id == 2 && l.holding("Batman Begins") == nil && l.holding(nil) == nil)
    }

    private func tvdb(_ answer: @escaping @Sendable (WebAsk) -> JSON?) -> Tvdb { Tvdb(http: web(answer), key: nil, service: "https://service.example", kept: MemoryStore(), pause: {}) }

    @Test func seriesComeFromTheirLists() async {
        let t = tvdb { a in
            if a.path.hasSuffix("/search") {
                #expect(a.query["type"] == "list" && a.query["query"] == "star & wars")
                return ["data": [["tvdb_id": "7", "name": "Star Wars", "image_url": "/banners/a.jpg"], ["name": "no number"], ["tvdb_id": "8", "name": "Other", "image_url": "https://x.example/b.jpg"]]]
            }
            if a.path.hasSuffix("/lists/7/extended") {
                return ["data": ["name": "Star Wars", "overview": "Far away.", "image": "/c.jpg", "entities": [["order": 2, "seriesId": 20, "movieId": 0], ["order": 1, "movieId": 10], ["order": 3]]]]
            }
            if a.path.hasSuffix("/movies/10/extended") { return ["data": ["name": "A New Hope", "image": "/m.jpg", "year": "1977", "remoteIds": [["id": "11"], ["id": "tt0076759"]]]] }
            if a.path.hasSuffix("/series/20/extended") { return ["data": ["name": "Andor"]] }
            return nil
        }
        let hits = await t.series(named: "  Star & Wars ")
        #expect(hits.map(\.id) == [7, 8] && hits[0].art == "https://artworks.thetvdb.com/banners/a.jpg" && hits[1].art == "https://x.example/b.jpg")
        #expect(await t.series(named: "st").isEmpty)
        let list = await t.list(7)
        #expect(list?.entries == [.init(isMovie: true, number: 10), .init(isMovie: false, number: 20)] && list?.story == "Far away.")
        let film = await t.title(.init(isMovie: true, number: 10)), show = await t.title(.init(isMovie: false, number: 20))
        #expect(film?.id == "tt0076759" && film?.type == "movie" && film?.releaseInfo == "1977")
        #expect(show?.id == "tvdb:series:20" && show?.type == "series")
        #expect(await t.list(99) == nil)
    }

    @Test func installedAddonsAreFoundByNameAndNeverByTheirSecrets() {
        func addon(_ name: String, _ about: String = "", url: String, adult: Bool = false) -> JSON.Object {
            ["transportUrl": .string(url), "manifest": ["id": .string("org.\(name.lowercased())"), "name": .string(name), "description": .string(about), "behaviorHints": ["adult": .bool(adult)]]]
        }
        let all = [addon("Subtle", "Has Cinema words", url: "https://a.example/secretkey/manifest.json"), addon("My Cinema", url: "https://b.example/manifest.json"),
                   addon("Cinema", url: "https://c.example/manifest.json"), addon("Cinema X", url: "https://d.example/manifest.json", adult: true)]
        #expect(AddonManager.named("cinema", among: all, adult: false).map(\.name) == ["Cinema", "My Cinema", "Subtle"])
        #expect(AddonManager.named("cinema", among: all, adult: true).map(\.name) == ["Cinema", "Cinema X", "My Cinema", "Subtle"])
        #expect(AddonManager.named("secretkey", among: all, adult: true).isEmpty && AddonManager.named("c", among: all, adult: true).isEmpty)
        #expect(AddonManager.named("b.example", among: all, adult: true).map(\.name) == ["My Cinema"])
    }

    private static func anime(_ id: Int, _ name: String, _ format: String = "TV", _ more: JSON.Object = [:]) -> JSON {
        .object((["id": JSON(id), "type": "ANIME", "format": .string(format), "title": ["english": .string(name)], "coverImage": ["large": "p"]] as JSON.Object).merging(more))
    }

    @Test func aCharacterBringsTheirAnime() async {
        let hero: JSON = ["name": ["full": "Hero", "native": "英雄"], "image": ["large": "h"]]
        let byCharacter = web { a in
            guard a.host.contains("anilist") else { return nil }
            return ["data": ["m": ["media": []], "c": ["characters": [["name": ["full": "Hero", "native": "Hero"], "media": ["edges": .array([
                Self.anime(1, "The Film", "MOVIE"), Self.anime(2, "Show"), Self.anime(3, "Show"), ["id": 9, "type": "MANGA", "title": ["english": "Book"]], Self.anime(4, "More"), Self.anime(5, "Rest"),
            ].map { ["node": $0] })]]]]]]
        }
        let c = await browsing(byCharacter).character("hero")
        #expect(c?.name == "Hero" && c?.native == nil && c?.anime.map(\.name) == ["Show", "More", "Rest"])
        let byTitle = web { _ in
            ["data": ["m": ["media": [Self.anime(1, "Great Quest", "TV", ["characters": ["nodes": [hero]], "relations": ["edges": [["node": Self.anime(2, "Great Quest 2")]]]])]], "c": ["characters": []]]]
        }
        let t = await browsing(byTitle).character("great quest")
        #expect(t?.name == "Hero" && t?.native == "英雄" && t?.anime.map(\.name) == ["Great Quest", "Great Quest 2"])
        #expect(await browsing(byTitle).character("something else") == nil)
        #expect(await browsing(byTitle, profile: child(9)).character("great quest") == nil)
        #expect(await browsing(byTitle, settings: ["hideContent": ["anime": true]]).character("great quest") == nil)
    }

    @Test func aGenreMixesFilmsAndShows() async {
        let asked = Locked<[WebAsk]>([])
        let http = web { a in
            asked.withLock { $0.append(a) }
            if a.path == "discover/movie" { return a.page == 1 ? results([film(1), film(2), film(3)]) : results([]) }
            if a.path == "discover/tv" { return a.page < 3 ? results([show(a.page * 10)]) : results([]) }
            return nil
        }
        let mix = browsing(http).mix("Comedy", .all)
        var s = await mix.more()
        #expect(s.items.map(\.name) == ["Film 1", "Show 10", "Film 2", "Film 3"] && !s.done && s.failure == nil)
        s = await mix.more(); s = await mix.more()
        #expect(s.items.count == 5 && s.done)
        #expect(asked.withLock { $0.filter { $0.path == "discover/movie" }.count } == 2, "films ran out first")
        _ = await browsing(http).mix("Comedy", .films).more()
        #expect(asked.withLock { $0.last!.path } == "discover/movie" && asked.withLock { $0.last!.query["with_watch_providers"] } == nil)
        let service = StreamingService.all[0]
        _ = await browsing(http).mix("Comedy", .service(service.key)).more()
        #expect(asked.withLock { $0.last!.query["with_watch_providers"] } == service.ids && asked.withLock { $0.last!.query["watch_region"] } != nil)
    }

    @Test func aFailedPageOfAGenreIsAskedAgain() async {
        let down = Locked(true)
        let http = StubHTTP { r in down.withLock { $0 } ? HTTPResponse(500, "") : HTTPResponse(200, results([film(1)]).serialized) }
        let mix = browsing(http).mix("Horror", .films)
        #expect(await mix.more().failure != nil)
        down.withLock { $0 = false }
        let s = await mix.more()
        #expect(s.failure == nil && s.items.count == 1)
    }

    @Test func aGenreNeedsNoKey() async {
        let http = web { a in
            guard a.path.contains("genre=Drama") || a.path.contains("top") else { return nil }
            let series = a.path.contains("/series/")
            return ["metas": [["id": .string(series ? "tt2" : "tt1"), "type": .string(series ? "series" : "movie"), "name": .string(series ? "Show" : "Film"), "poster": "p"]]]
        }
        #expect(await browsing(http, key: nil).mix("Drama", .all).more().items.map(\.id) == ["tt1", "tt2"])
    }

    @Test func surprisesAreRememberedForTwoWeeks() {
        let now = Locked(1_000_000_000_000), store = MemoryStore()
        let m = SurpriseMemory(store, now: { now.withLock { $0 } })
        for i in 0..<90 { m.add("t\(i)") }
        m.add("t50")
        #expect(m.given.count == 80 && m.given.contains("t89") && !m.given.contains("t0"))
        now.withLock { $0 += 15 * 86_400_000 }
        #expect(m.given.isEmpty)
        m.add("a")
        #expect(m.given == ["a"])
    }

    @Test func aSurpriseIsNoneOfThoseLeftOut() async {
        let http = web { a in a.path.hasPrefix("discover") ? nil : a.path.contains("movie") ? results([film(1), film(2, nil, ["genre_ids": [16]])]) : results([]) }
        for _ in 0..<8 { #expect(await browsing(http).surprise(leaves: ["tmdb:movie:3"], hidesAnimation: true)?.name == "Film 1") }
        #expect(await browsing(web { _ in results([]) }).surprise(leaves: []) == nil)
    }
}
