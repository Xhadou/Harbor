import Foundation
import Testing
@testable import HarborKit

private func connection(_ id: String = "a") -> ServerConnection {
    ServerConnection(id: id, profile: "p", provider: .plex, name: "Den", origin: "http://\(id)", userId: "u", priority: 0)
}

@Suite struct HeldCopyTests {
    @Test func aServersCopyReadsAsARelease() {
        var v = version("7", file: "The.Martian.2015.mkv")
        (v.resolution, v.videoCodec, v.dolbyVisionProfile, v.audioCodec, v.atmos, v.sizeBytes) = ("2160p", "hevc", "8", "truehd", true, 21_474_836_480)
        let held = HeldCopy.server(ServerCopy(connection: connection(), item: item(), version: v))
        let facts = SourceDescription.facts(held.parsed)
        #expect(facts.quality.hasPrefix("4K") && facts.facts.contains("Dolby Vision") && facts.facts.contains("HEVC") && facts.facts.contains("20 GB"))
        #expect(facts.facts.contains("Dolby TrueHD") && held.stream.addonName == "Den" && held.stream.behaviorHints?.notWebReady == true)
    }

    @Test func itsAddressSaysNothingOfTheServer() {
        let copy = ServerCopy(connection: connection(), item: item(), version: version("/library/parts/1?x=y&z"))
        #expect(ServerCopy.isAddress(copy.address) && !copy.address.contains("http") && copy.address != ServerCopy(connection: connection(), item: item(), version: version("2")).address)
        #expect(!ServerCopy.isAddress("https://a/b.mkv") && !ServerCopy.isAddress(nil))
        let parts = ServerCopy.parts(of: copy.address)
        #expect(parts?.connection == connection().id && parts?.item == item().id && parts?.version == "/library/parts/1?x=y&z")
        #expect(ServerCopy.parts(of: "https://a/b?c=1&i=2&v=3") == nil)
        // What the list of downloads keeps of it.
        let kept = DownloadSource(copy.stream)
        #expect(kept.url == copy.address && !kept.needsHeaders)
    }

    @Test func thePlayerGetsTheTokenAsAHeader() {
        let copy = ServerCopy(connection: connection(), item: item(), version: version("1"))
        let s = copy.stream(playing: ServerPlayback(url: "http://a/f", headers: ["X-Plex-Token": "t"], direct: true, versionId: "1", quality: .original, subtitles: []))
        #expect(s.url == "http://a/f" && s.behaviorHints?.proxyHeaders?["request"]?["X-Plex-Token"]?.string == "t")
        #expect(copy.stream.behaviorHints?.proxyHeaders == nil)
    }

    @Test func aTitleIsKnownByAnyOfItsIds() {
        let i = ServerIdentity(ids: ["tt42:1:2", "tmdb:tv:8"], season: 1, episode: 2)
        #expect(i.imdbId == "tt42" && i.tmdbId == 8 && i.id(.series) == "tt42" && ServerIdentity(tmdbId: 8).id(.series) == "tmdb:tv:8" && ServerIdentity(tvdbId: 3).id(.movie) == nil)
    }

    @Test func theServersPlaceCountsWhenItIsTheLater() {
        let p = ServerProgress(positionMs: 60_000, durationMs: 600_000, played: false, updatedAt: 100)
        #expect(p.startMs(own: nil) == 60_000 && p.startMs(own: 99) == 60_000 && p.startMs(own: 100) == nil)
        #expect(ServerProgress(positionMs: 60_000, durationMs: nil, played: true, updatedAt: 100).startMs(own: nil) == nil)
        #expect(ServerProgress(positionMs: 4_000, durationMs: nil, played: false, updatedAt: 100).startMs(own: nil) == nil)
    }
}

@Suite struct ServerReportTests {
    @Test func toldEveryQuarterMinuteOnAPauseAndAtTheEnd() {
        var r = ServerReports(point: nil)
        #expect(r.tick(0, 600_000, paused: false, ended: false, now: 0) == nil)
        #expect(r.tick(14_000, 600_000, paused: false, ended: false, now: 14_000) == nil)
        #expect(r.tick(15_000, 600_000, paused: false, ended: false, now: 15_000) == .at)
        #expect(r.tick(20_000, 600_000, paused: true, ended: false, now: 20_000) == .at)
        #expect(r.tick(20_000, 600_000, paused: true, ended: false, now: 60_000) == nil)
        #expect(r.tick(590_000, 600_000, paused: false, ended: false, now: 61_000) == nil)
        #expect(r.tick(590_000, 600_000, paused: true, ended: false, now: 62_000) == .watched)
        #expect(r.tick(600_000, 600_000, paused: false, ended: true, now: 63_000) == .watched)
        #expect(r.tick(600_000, 600_000, paused: false, ended: true, now: 64_000) == nil && r.left(600_000, 600_000) == nil)
    }

    @Test func aTrailerIsNobodysProgress() {
        var r = ServerReports(point: nil)
        #expect(r.tick(0, 149_000, paused: false, ended: false, now: 0) == nil && r.tick(100, 149_000, paused: true, ended: false, now: 99_000) == nil && r.left(100, 149_000) == nil)
        #expect(ServerReports(point: 0.5).left(400_000, 600_000) == .watched && ServerReports(point: nil).left(400_000, 600_000) == .at && ServerReports(point: nil).left(0, 600_000) == nil)
    }

    @Test func everyServersOwnItemIsToldAndBothEpisodesOfOneFile() {
        func ep(_ id: String, _ c: String, _ e: Int) -> ServerItem { item(id, on: c, .episode, "", .init(tmdbId: 8, season: 1, episode: e), [version(id)]) }
        let all = [ep("3", "a", 3), ep("4", "a", 4), ep("5", "a", 5), ep("3", "b", 3), item("film", .movie, "F", .init(tmdbId: 8))]
        #expect(all.told(.init(tmdbId: 8, season: 1, episode: 3, episodeEnd: 4)).map(\.key) == ["a:3", "a:4", "b:3"])
        #expect(all.told(.init(tmdbId: 8, season: 1, episode: 5)).map(\.key) == ["a:5"] && all.told(.init(tmdbId: 8)).map(\.key) == ["a:film"])
    }
}

@Suite struct ServerShelfTests {
    private func title(_ name: String, _ kind: ServerTitle.Kind = .movie, on: [String] = ["a"], library: String = "a:l", year: Int = 2000, added: Int = 0, genres: [String] = []) -> ServerTitle {
        var t = ServerTitle(id: name, kind: kind, identity: .init(), name: name, year: year)
        t.itemKeys = ["a:\(name)"]; t.connections = on; t.libraries = [library]; t.addedAt = added; t.genres = genres
        return t
    }

    @Test func narrowedAndSorted() {
        let all = [title("Beta", year: 2001, added: 1, genres: ["Drama"]), title("alpha", on: ["b"], library: "b:k", year: 2003, added: 3), title("Show", .series, added: 2, genres: ["Drama", "Crime"])]
        var s = ServerShelf()
        #expect(s.shown(all).map(\.name) == ["alpha", "Show", "Beta"])
        #expect(s.shown(all, settled: false).map(\.name) == ["Beta", "alpha", "Show"])
        (s.sort, s.descending) = (.title, false)
        #expect(s.shown(all).map(\.name) == ["alpha", "Beta", "Show"])
        s.kind = .movie
        #expect(s.shown(all).count == 2)
        s.server = "b"
        #expect(s.shown(all).map(\.name) == ["alpha"])
        (s.server, s.kind, s.library) = (nil, .all, "k")
        #expect(s.shown(all).map(\.name) == ["alpha"])
        (s.library, s.genres) = (nil, ["Drama", "Crime"])
        #expect(s.shown(all).map(\.name) == ["Show"])
        (s.genres, s.text) = ([], " BET ")
        #expect(s.shown(all).map(\.name) == ["Beta"])
        #expect(ServerShelf.genres(all).map(\.name) == ["Crime", "Drama"] && ServerShelf.genres(all).map(\.count) == [1, 2])
    }

    @Test func collectionsAreFoundByATitleInThem() {
        let sets = [ServerCollection(connectionId: "a", serverId: "1", name: "True events"), ServerCollection(connectionId: "b", serverId: "2", name: "Westerns")]
        let members = ["a:1": Set(["a:Argo"]), "b:2": Set(["b:x"])]
        var s = ServerShelf()
        #expect(s.shown(sets, members: members, titles: [title("Argo")]).count == 2)
        s.text = "arg"
        #expect(s.shown(sets, members: members, titles: [title("Argo")]).map(\.name) == ["True events"] && s.shown(sets, members: [:], titles: [title("Argo")]).isEmpty)
        s.text = "west"
        #expect(s.shown(sets, members: members, titles: []).map(\.name) == ["Westerns"])
    }

    @Test func leftAsTheCurrentAppKeepsIt() {
        let store = MemoryStore()
        store.set(#"{"type":"series","genres":["Drama"],"sort":"year","sortDir":"asc","server":"a","library":"all"}"#, for: "library.filters.media-servers.p")
        var s = ServerShelf(store, section: "media-servers", profile: "p")
        #expect(s.kind == .series && s.genres == ["Drama"] && s.sort == .year && !s.descending && s.server == "a" && s.library == nil)
        s.library = "l"; s.descending = true; s.text = "x"
        s.keep(store, section: "media-servers", profile: "p")
        s.text = ""
        #expect(ServerShelf(store, section: "media-servers", profile: "p") == s && ServerShelf(store, section: "local", profile: "p") == ServerShelf())
    }

    @Test func onlyTheShowsNameIsSearchedFor() {
        #expect(Browsing.searchWords("Grimm s01e02 Bears") == "Grimm" && Browsing.searchWords("Frasier Season 2") == "Frasier" && Browsing.searchWords("Snatch") == "Snatch")
        #expect(Browsing.searchWords("s01e02") == "s01e02")
    }
}
