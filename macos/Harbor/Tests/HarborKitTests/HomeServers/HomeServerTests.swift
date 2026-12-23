import Foundation
import Testing
@testable import HarborKit

func version(_ id: String, file: String? = nil, span: (Int, Int, Int)? = nil, height: Int? = nil, kbps: Int? = nil) -> ServerVersion {
    var v = ServerVersion(id: id)
    v.filename = file
    v.take(span.map { EpisodeSpan(season: $0.0, episode: $0.1, episodeEnd: $0.2) })
    v.height = height
    v.bitrateKbps = kbps
    return v
}

func item(_ id: String = "1", on: String = "a", _ kind: ServerItem.Kind = .movie, _ title: String = "Example", _ identity: ServerIdentity = .init(tmdbId: 42),
          _ versions: [ServerVersion] = [version("v1")], parent: String? = nil) -> ServerItem {
    ServerItem(id: id, connectionId: on, libraryId: "l", kind: kind, title: title, identity: identity, versions: versions, parentId: parent)
}

private func episode(_ s: Int, _ e: Int, _ end: Int? = nil, tmdb: Int? = 8) -> ServerIdentity { .init(tmdbId: tmdb, season: s, episode: e, episodeEnd: end) }

/// tests/media-server.test.ts.
@Suite struct ServerRulesTests {
    @Test func anyIdInCommonIsTheSameTitleAndEpisodesStayApart() {
        #expect(ServerIdentity(tmdbId: 42).matches(.init(tmdbId: 42)) && ServerIdentity(imdbId: "tt42").matches(.init(tmdbId: 1, imdbId: "tt42")))
        #expect(!ServerIdentity(tvdbId: 42, season: 1, episode: 2).matches(.init(tvdbId: 42, season: 1, episode: 3)))
        #expect(!ServerIdentity(tmdbId: 42).matches(.init(tmdbId: 43)) && !ServerIdentity().matches(.init()))
    }

    @Test func addressesLoseWhatDoesNotBelongInThem() {
        #expect(ServerAddress.normalized("https://user:pass@Example.test:8920/emby/?token=secret#x") == "https://example.test:8920/emby")
        #expect(ServerAddress.normalized("file:///tmp/media") == nil && ServerAddress.normalized("  ") == nil)
        #expect(ServerAddress.normalized("nas.local:80") == "http://nas.local")
    }

    @Test func aBareNameIsTriedWithBothSchemesAndTheUsualPort() {
        #expect(ServerAddress.candidates("home.local", .jellyfin) == [
            "http://home.local", "http://home.local:8096", "https://home.local", "https://home.local:8096",
        ])
        #expect(ServerAddress.candidates("192.168.1.20:32400", .plex) == ["http://192.168.1.20:32400", "https://192.168.1.20:32400"])
        #expect(ServerAddress.candidates("https://tv.example.test/jellyfin/", .jellyfin).first == "https://tv.example.test/jellyfin")
    }

    @Test func nothingIsAskedOutsideTheServersAddress() {
        #expect(ServerAddress.url("http://nas:8096/media", "/Users/1")?.absoluteString == "http://nas:8096/media/Users/1")
        #expect(ServerAddress.url("http://nas:32400", "/:/timeline?a=1")?.absoluteString == "http://nas:32400/:/timeline?a=1")
        #expect(ServerAddress.url("http://nas:8096", "http://nas:8096/x.srt") != nil)
        #expect(ServerAddress.url("http://nas:8096", "https://nas:8096/x") == nil && ServerAddress.url("http://nas:8096", "http://evil.example/x") == nil)
        #expect(ServerAddress.url("http://nas:8096", "http://a:b@nas:8096/x") == nil)
    }

    @Test func copiesOfAFilmAreOneTitleAndEpisodesCountForTheirShow() {
        let titles = ServerTitle.group([
            item(), item("2", on: "b", .movie, "Example", .init(tmdbId: 42), [version("v2")]),
            item("s", .series, "Show", .init(tvdbId: 7), []), item("season", .season, "Season 1", .init(tvdbId: 7), []),
            item("ep", .episode, "Pilot", .init(tvdbId: 7, season: 1, episode: 1), [version("ev")]),
            item("stray", .episode, "Nobody's", .init(season: 1, episode: 1)),
        ])
        #expect(titles.count == 2 && titles[0].connections == ["a", "b"] && titles[0].versions == 2)
        #expect(titles[1].kind == .series && titles[1].episodes == 1 && titles[1].name == "Show")
    }

    @Test func titlesWithoutAnIdGoByNameAndYear() {
        var one = item("1", .movie, "Home Video", .init()), two = item("2", on: "b", .movie, " home video", .init())
        one.year = 2001; two.year = 2001
        #expect(ServerTitle.group([one, two]).count == 1)
        two.year = 2002
        #expect(ServerTitle.group([one, two]).count == 2)
    }

    @Test func anEpisodeIsFoundExactlyOrInAFileThatCoversIt() {
        let two = [item("1", .episode, "", episode(1, 1)), item("2", .episode, "", episode(1, 2))]
        #expect(two.matching(episode(1, 2)).map(\.id) == ["2"])
        let span = item("span", .episode, "", episode(1, 1, 2), [version("p", file: "Show.S01E01-E02.mkv", span: (1, 1, 2))])
        #expect([span].matching(episode(1, 2)).map(\.id) == ["span"])
        #expect([span, item("exact", .episode, "", episode(1, 2))].matching(episode(1, 2)).map(\.id) == ["exact"])
        // Each server for itself.
        let other = item("other", on: "b", .episode, "", episode(1, 2), [version("x")])
        #expect([other, span].matching(episode(1, 2)).map(\.id) == ["other", "span"])
    }

    @Test func anEpisodeGoesByItsShow() {
        let all = [item("show", .series, "Show", .init(tmdbId: 8), []), item("ep", .episode, "", .init(tmdbId: 999, season: 1, episode: 2), parent: "show")]
        #expect(all.matching(episode(1, 2)).map(\.id) == ["ep"] && all.episodes(of: .init(tmdbId: 8)).map(\.id) == ["ep"])
        #expect(all.matching(.init(tmdbId: 8)).isEmpty)
    }

    @Test func oneFileOfTwoEpisodesIsListedOnce() {
        let file = "Show.S01E01-E02.mkv"
        let second = item("e2", .episode, "", episode(1, 2), [version("p2", file: file, span: (1, 1, 2))])
        let first = item("e1", .episode, "", episode(1, 1), [version("p1", file: file, span: (1, 1, 2))])
        #expect([second, first].episodes(of: .init(tmdbId: 8)).map(\.id) == ["e1"])
        var there = second
        there.connectionId = "b"
        #expect([there, first].episodes(of: .init(tmdbId: 8)).count == 2)
    }

    @Test func aFileThatFitsIsSentAsItIs() {
        #expect(ServerQuality.hd4.fits(version("a", height: 720, kbps: 3900)) && !ServerQuality.hd4.fits(version("a", height: 1080, kbps: 3900)))
        #expect(ServerQuality.original.fits(version("a", height: 2160, kbps: 80_000)) && ServerQuality.low.fits(version("a")))
    }

    @Test func playNeverCrossesOverUnasked() {
        func copy(_ c: String, _ v: String = "v1") -> ServerCopy {
            ServerCopy(connection: ServerConnection(id: c, profile: "p", provider: .plex, name: c, origin: "http://\(c)", userId: "u", priority: 0, now: 1), item: item(on: c), version: version(v))
        }
        #expect(PlaybackPlace.local.decide(local: 0, copies: [copy("a")], preferred: nil) == .choose)
        #expect(PlaybackPlace.online.decide(local: 1, copies: [copy("a")], preferred: nil) == .online)
        #expect(PlaybackPlace.ask.decide(local: 0, copies: [], preferred: nil) == .online)
        #expect(PlaybackPlace.homeServer.decide(local: 1, copies: [copy("a")], preferred: "b") == .choose)
        #expect(PlaybackPlace.homeServer.decide(local: 0, copies: [copy("a")], preferred: nil) == .server(copy("a")))
        #expect(PlaybackPlace.homeServer.decide(local: 0, copies: [copy("a"), copy("b")], preferred: nil) == .choose)
        #expect(PlaybackPlace.homeServer.decide(local: 0, copies: [copy("a"), copy("b")], preferred: "b") == .server(copy("b")))
        #expect(PlaybackPlace.homeServer.decide(local: 0, copies: [copy("a"), copy("a", "v2")], preferred: "a") == .choose)
    }

    @Test func whereToLookFirstReadsAsTheCurrentAppReadsIt() {
        #expect(PlaybackPlace(settings: nil) == .online)
        #expect(PlaybackPlace(settings: ["localPlaybackMode": "local"]) == .local)
        #expect(PlaybackPlace(settings: ["playbackSourcePreference": "ask", "_playbackSourcePreferenceV1": true]) == .online)
        let chosen = applied(JSON.Object(), PlaybackPlace.ask.changes)
        #expect(PlaybackPlace(settings: chosen) == .ask)
    }
}

@Suite struct ServerConnectionTests {
    private let store = MemoryStore(), secrets = MemoryStore()

    @Test func theDocumentKeepsWhatItDoesNotKnow() throws {
        store.set(#"[{"id":"c","profileId":"p","provider":"emby","name":"NAS","origin":"http://nas:8096","userId":"u","enabled":true,"future":{"a":1},"remoteBitrateKbps":4000,"refreshEveryDays":3,"refreshInterval":"custom"}]"#, for: ServerConnections.key)
        let all = ServerConnections(store: store, secrets: secrets)
        let c = try #require(all.of("p").first)
        #expect(c.quality == .hd4 && c.every == (3, .days) && c.refreshMs == 3 * 86_400_000 && all.of("q").isEmpty)
        all.update("c", profile: "p") { $0.enabled = false }
        let kept = try JSON(parsing: #require(store.string(ServerConnections.key)))[0]
        #expect(kept?["future"] == ["a": 1] && kept?["enabled"] == false)
    }

    @Test func tokensAreOnlyInTheKeychainAndGoWithTheServer() {
        let all = ServerConnections(store: store, secrets: secrets)
        let c = ServerConnection(id: "c", profile: "p", provider: .jellyfin, name: "NAS", origin: "http://nas:8096", userId: "u", priority: 0)
        all.save(c, token: "SECRET")
        #expect(all.token(c) == "SECRET" && secrets.keys == ["media-server.token.v1.p.c"] && store.string(ServerConnections.key)?.contains("SECRET") == false)
        #expect(all.removeAll(of: "p") == ["c"] && secrets.keys.isEmpty && all.of("p").isEmpty)
    }

    @Test func aListGrowsOldAsItsOwnScheduleSays() {
        var c = ServerConnection(profile: "p", provider: .plex, name: "", origin: "", userId: "", priority: 0)
        #expect(c.refresh == .daily && c.syncDue(now: 0))
        c.lastSyncAt = 1000
        #expect(!c.syncDue(now: 86_400_999) && c.syncDue(now: 86_401_000))
        c.every = (30, .minutes)
        #expect(c.refresh == .custom && c.syncDue(now: 1_801_000) && !c.syncDue(now: 1_800_999))
        c.refresh = .manual
        #expect(!c.syncDue(now: .max) && c.refreshMs == nil)
        c.refresh = .launch
        #expect(c.syncDue(now: 1001) && c.refreshMs == nil)
        c.enabled = false
        #expect(!c.syncDue(now: .max))
        let weekly = ServerConnection(document: ["refreshInterval": "weekly"])
        #expect(weekly.refresh == .custom && weekly.every == (7, .days))
    }
}

/// The adapters against canned servers.
@Suite struct ServerAdapterTests {
    private static func connection(_ p: ServerProvider, quality: ServerQuality = .original) -> ServerConnection {
        var c = ServerConnection(id: "c", profile: "p", provider: p, name: "NAS", origin: "http://nas:1/base", userId: "u 1", priority: 0)
        c.quality = quality
        return c
    }

    private static let film = """
        {"Id":"f1","Type":"Movie","Name":"One","ProductionYear":2020,"ProviderIds":{"Tmdb":"42","Imdb":"tt42"},"ParentId":"lib","ImageTags":{"Primary":"t g"},
         "RunTimeTicks":72000000000,"UserData":{"PlaybackPositionTicks":6000000000,"Played":false,"LastPlayedDate":"2026-01-02T03:04:05.1234567Z"},
         "MediaSources":[{"Id":"m1","Name":"One 4K","Path":"/films/One.2020.2160p.WEB-DL.mkv","Container":"mkv","Size":9000,"Bitrate":20000000,"SupportsDirectPlay":true,
          "MediaStreams":[{"Type":"Video","Codec":"hevc","Width":3840,"Height":1920,"VideoRangeType":"DOVIWithHDR10","Profile":"Main 10"},
           {"Type":"Audio","Codec":"eac3","Channels":6,"Title":"Dolby Atmos"},{"Type":"Subtitle","Index":3,"Codec":"srt","Language":"ger","IsExternal":true},{"Type":"Subtitle","Index":4,"IsExternal":false}]}]}
        """

    @Test func jellyfinSignsInAndReadsATitle() async throws {
        let http = StubHTTP { r in
            if r.url.hasSuffix("/Users/AuthenticateByName") {
                return r.bodyText.contains(#""Pw":"pw""#) ? HTTPResponse(200, #"{"User":{"Id":"u 1","Name":"Ann"},"AccessToken":"TOK"}"#) : HTTPResponse(401, "")
            }
            if r.url.contains("/Views") { return HTTPResponse(200, #"{"Items":[{"Id":"lib","Name":"Films","CollectionType":"movies"}]}"#) }
            return HTTPResponse(200, #"{"Items":[\#(Self.film)],"TotalRecordCount":1}"#)
        }
        let way = ServerWay(http: http) { _ in "TOK" }
        let (origin, who) = try await way.signIn(.jellyfin, address: "nas:1/base", .init(username: "ann", password: "pw"))
        #expect(origin == "http://nas:1/base" && who == ServerSignIn(userId: "u 1", userName: "Ann", token: "TOK"))
        await #expect(throws: ServerError.status(401)) { try await way.signIn(.jellyfin, address: "nas:1", .init(username: "ann", password: "no")) }

        let c = Self.connection(.jellyfin), adapter = way.adapter(c)
        let library = try #require(try await adapter.libraries(c).first)
        #expect(http.sent.last?.url == "http://nas:1/base/Users/u%201/Views" && http.sent.last?.headers["Authorization"]?.hasSuffix(#"Token="TOK""#) == true)
        let page = try await adapter.page(c, library, cursor: nil), f = try #require(page.items.first), v = try #require(f.versions.first)
        #expect(page.cursor == nil && f.identity == .init(tmdbId: 42, imdbId: "tt42") && f.posterPath == "Items/f1/Images/Primary?tag=t%20g&maxHeight=600&quality=90")
        #expect(v.resolution == "2160p" && v.height == 1920 && v.bitrateKbps == 20_000 && v.atmos == true && v.dolbyVisionProfile == "Main 10" && v.hdr == "DOVIWithHDR10")
        #expect(f.progress?.positionMs == 600_000 && f.progress?.durationMs == 7_200_000 && (f.progress?.updatedAt ?? 0) > 1_767_000_000_000)

        let direct = try await adapter.playback(c, f, version: "m1", quality: .original, startMs: 0, session: nil)
        #expect(direct.direct && direct.url == "http://nas:1/base/Videos/f1/stream?Static=true&MediaSourceId=m1")
        // The sign-in goes beside the address, never in it, and without a comma.
        #expect(direct.headers == ["Authorization": #"MediaBrowser Token="TOK""#] && !direct.url.contains("TOK"))
        #expect(direct.subtitles.map(\.url) == ["http://nas:1/base/Videos/f1/m1/Subtitles/3/Stream.srt"])
    }

    @Test func embyKeepsItsOwnHeadersAndConvertsWhatIsTooBig() async throws {
        let refuses = Locked(false)
        let http = StubHTTP { r in
            guard r.url.contains("PlaybackInfo") else { return HTTPResponse(200, "") }
            return refuses.withLock { $0 } ? HTTPResponse(400, "") : HTTPResponse(200, #"{"PlaySessionId":"s9","MediaSources":[{"Id":"m1","TranscodingUrl":"/videos/f1/master.m3u8?PlaySessionId=s9"}]}"#)
        }
        let c = Self.connection(.emby, quality: .hd4), adapter = ServerWay(http: http) { _ in "TOK" }.adapter(c)
        let f = try #require(JellyfinServer.item(try JSON(parsing: Self.film), "c", ServerLibrary(id: "l", name: "", kind: .movie)))
        let p = try await adapter.playback(c, f, version: "m1", quality: .hd4, startMs: 5000, session: nil)
        #expect(!p.direct && p.sessionId == "s9" && p.url == "http://nas:1/base/videos/f1/master.m3u8?PlaySessionId=s9&api_key=TOK" && p.headers == ["X-Emby-Token": "TOK"])
        #expect(http.sent.last?.headers["X-Emby-Authorization"] != nil && http.sent.last?.headers["Authorization"] == nil)
        #expect(try JSON(parsing: #require(http.sent.last?.body))["MaxStreamingBitrate"] == 4_000_000)
        refuses.withLock { $0 = true }
        let old = try await adapter.playback(c, f, version: "m1", quality: .hd4, startMs: 5000, session: "mine")
        #expect(old.sessionId == "mine" && old.url.contains("/Videos/f1/master.m3u8?MediaSourceId=m1") && old.url.contains("MaxHeight=720") && old.url.contains("StartTimeTicks=50000000"))
        // Saved, it is the file as it is, whatever quality it plays in.
        let file = try adapter.file(c, f, version: "m1")
        #expect(file == ServerFile(url: "http://nas:1/base/Videos/f1/stream?Static=true&MediaSourceId=m1", headers: ["X-Emby-Token": "TOK"]))
        #expect(throws: ServerError.noVersion) { try adapter.file(c, f, version: "gone") }
        var never = c
        never = ServerConnection(document: never.document.merging(["transcodeFallback": false]))
        await #expect(throws: ServerError.conversionOff) { try await adapter.playback(never, f, version: "m1", quality: .hd4, startMs: 0, session: nil) }
    }

    @Test func aRedirectIsNotFollowedWithTheSignIn() async {
        let way = ServerWay(http: StubHTTP { _ in HTTPResponse(302, "") }) { _ in "TOK" }
        await #expect(throws: ServerError.redirect) { try await way.adapter(Self.connection(.plex)).libraries(Self.connection(.plex)) }
    }

    @Test func aServerThatCountsMoreThanItGivesStillEnds() async throws {
        let http = StubHTTP { r in HTTPResponse(200, r.url.contains("StartIndex=0") ? #"{"Items":[\#(Self.film)],"TotalRecordCount":5}"# : #"{"Items":[],"TotalRecordCount":5}"#) }
        let c = Self.connection(.jellyfin), adapter = ServerWay(http: http) { _ in nil }.adapter(c), l = ServerLibrary(id: "l", name: "", kind: .movie)
        let first = try await adapter.page(c, l, cursor: nil)
        #expect(first.cursor == "1")
        #expect(try await adapter.page(c, l, cursor: "1").cursor == nil)
    }

    private static let episode = """
        {"ratingKey":7,"type":"episode","title":"Two","grandparentGuid":"tmdb://8","grandparentRatingKey":3,"parentIndex":1,"index":2,"viewOffset":60000,"duration":1200000,"lastViewedAt":100,
         "Media":[{"videoResolution":"1080","bitrate":6000,"width":1920,"height":1080,"videoCodec":"h264","audioCodec":"aac","Part":[{"key":"/library/parts/9/file.mkv","file":"/tv/Show.S01E02.mkv","size":5,
          "Stream":[{"id":1,"streamType":3,"key":"/library/streams/1","languageCode":"eng"},{"id":2,"streamType":3}]}]}]}
        """

    @Test func plexReadsEachKindInTurn() async throws {
        let http = StubHTTP { r in
            if r.url.hasSuffix("/library/sections") { return HTTPResponse(200, #"{"MediaContainer":{"Directory":[{"key":"1","type":"show","title":"TV"},{"key":"2","type":"artist","title":"Music"}]}}"#) }
            return HTTPResponse(200, r.url.contains("type=4") ? #"{"MediaContainer":{"totalSize":1,"Metadata":[\#(Self.episode)]}}"# : #"{"MediaContainer":{"size":0}}"#)
        }
        let c = Self.connection(.plex), adapter = ServerWay(http: http) { _ in "TOK" }.adapter(c)
        let libraries = try await adapter.libraries(c)
        #expect(libraries.map(\.name) == ["TV"])
        var cursor: String?, got: [ServerItem] = []
        repeat { let p = try await adapter.page(c, libraries[0], cursor: cursor); got += p.items; cursor = p.cursor } while cursor != nil
        let e = try #require(got.first)
        #expect(got.count == 1 && e.identity == .init(tmdbId: 8, season: 1, episode: 2) && e.parentId == "3" && e.progress?.positionMs == 60_000)
        let p = try await adapter.playback(c, e, version: "/library/parts/9/file.mkv", quality: .original, startMs: 0, session: nil)
        #expect(p.url == "http://nas:1/base/library/parts/9/file.mkv" && p.headers == ["X-Plex-Token": "TOK"] && p.subtitles.map(\.url) == ["http://nas:1/base/library/streams/1"])
        let small = try await adapter.playback(c, e, version: nil, quality: .hd4, startMs: 61_000, session: nil)
        #expect(!small.direct && small.url.hasPrefix("http://nas:1/base/video/:/transcode/universal/start.m3u8?") && small.url.contains("offset=61"))
        #expect(http.sent.last?.url.contains("/decision?") == true)
        try await adapter.setWatched(c, e, true)
        #expect(http.sent.last?.url == "http://nas:1/base/:/scrobble?key=7&identifier=com.plexapp.plugins.library")
    }

    @Test func plexIsSignedInToOnItsOwnPage() async throws {
        let asked = Locked(0), opened = Locked<URL?>(nil)
        let http = StubHTTP { r in
            if r.url.contains("pins?strong") { return HTTPResponse(201, #"{"id":5,"code":"abcd"}"#) }
            if r.url.contains("/pins/5") { return HTTPResponse(200, asked.withLock { $0 += 1; return $0 } < 3 ? #"{"authToken":null}"# : #"{"authToken":"ACCOUNT"}"#) }
            #expect(r.headers["X-Plex-Token"] == "ACCOUNT")
            return HTTPResponse(200, """
                [{"name":"Off","provides":"server","accessToken":"A","presence":false,"connections":[{"uri":"https://off.example"}]},
                 {"name":"Player","provides":"player","accessToken":"B","connections":[{"uri":"https://no.example"}]},
                 {"name":"NAS","provides":"client,server","accessToken":"C","connections":[{"uri":"https://relay.example","relay":true},{"uri":"https://far.example"},{"uri":"http://10.0.0.2:32400","local":true}]}]
                """)
        }
        let secrets = MemoryStore()
        let servers = try await PlexSignIn(profile: "p", secrets: secrets, http: http, every: .milliseconds(1)).run { url in opened.withLock { $0 = url } }
        #expect(servers.map(\.name) == ["NAS", "Off"] && servers[0].origin == "http://10.0.0.2:32400" && servers[0].token == "C")
        let id = try #require(secrets.string("plex-auth.device.v1.p"))
        #expect(opened.withLock { $0 }?.absoluteString.contains("clientID=\(id)&code=abcd") == true)
        _ = PlexSignIn(profile: "p", secrets: secrets, http: http)
        #expect(secrets.string("plex-auth.device.v1.p") == id)
    }
}

@Suite struct ServerSyncTests {
    private let store = MemoryStore()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "servers-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func film(_ id: String, _ tmdb: Int) -> String { #"{"Id":"\#(id)","Type":"Movie","Name":"F\#(id)","ProviderIds":{"Tmdb":"\#(tmdb)"},"MediaSources":[{"Id":"m\#(id)"}]}"# }

    @Test func aServerIsReadAndWhatItNoLongerHasGoes() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let films = Locked([film("1", 1), film("2", 2)]), up = Locked(true)
        let http = StubHTTP { r in
            guard up.withLock({ $0 }) else { throw Unreachable() }
            if r.url.contains("/Views") { return HTTPResponse(200, #"{"Items":[{"Id":"movies","Name":"Films","CollectionType":"movies"},{"Id":"tv","Name":"TV","CollectionType":"tvshows"}]}"#) }
            if r.url.contains("ParentId=movies") { let f = films.withLock { $0 }; return HTTPResponse(200, #"{"Items":[\#(f.joined(separator: ","))],"TotalRecordCount":\#(f.count)}"#) }
            return HTTPResponse(200, """
                {"Items":[{"Id":"s","Type":"Series","Name":"Show","ProviderIds":{"Tmdb":"8"}},
                 {"Id":"e","Type":"Episode","Name":"One","SeriesId":"s","ParentIndexNumber":1,"IndexNumber":1,"ProviderIds":{"Tmdb":"777"},"MediaSources":[{"Id":"me"}]}],"TotalRecordCount":2}
                """)
        }
        let connections = ServerConnections(store: store, secrets: MemoryStore()), index = ServerIndex(folder: folder)
        connections.save(ServerConnection(id: "c", profile: "p", provider: .jellyfin, name: "NAS", origin: "http://nas", userId: "u", priority: 0))
        let sync = ServerSync(way: ServerWay(http: http) { _ in nil }, index: index, connections: connections)
        func run() async throws -> ServerError? { await sync.run(try #require(connections.find("c", profile: "p"))) }

        #expect(try await run() == nil)
        #expect(connections.find("c", profile: "p")?.lastSync?.message == "2 movies · 1 shows · 1 episodes · 3 versions · 0 duplicates · 0 unmatched · 0 removed")
        #expect(await index.items(["c"]).matching(.init(tmdbId: 8, season: 1, episode: 1)).map(\.id) == ["e"])
        films.withLock { _ = $0.removeLast() }
        #expect(try await run() == nil)
        // From the disk, as after a restart.
        let again = ServerIndex(folder: folder)
        #expect(await again.items(["c"]).map(\.id).sorted() == ["1", "e", "s"])

        up.withLock { $0 = false }
        #expect(try await run() == .unreachable)
        #expect(connections.find("c", profile: "p")?.lastSync?.ok == false && connections.find("c", profile: "p")?.lastSyncAt != nil)
        #expect(await index.items(["c"]).count == 3)

        // Only the films from now on.
        up.withLock { $0 = true }
        connections.update("c", profile: "p") { $0.libraries = ["movies"] }
        #expect(try await run() == nil)
        #expect(await index.items(["c"]).map(\.id) == ["1"])
    }

    @Test func aTitleSaidByHandStaysSaid() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = ServerIndex(folder: folder)
        await index.put([item("1", on: "c", .movie, "Wrong", .init(tmdbId: 1))], of: "c")
        await index.keep("c")
        await index.match(["c:1"], .init(tmdbId: 2, imdbId: "tt2"))
        #expect(await ServerIndex(folder: folder).items(["c"]).first?.identity == .init(tmdbId: 2, imdbId: "tt2"))
        await index.remove("c")
        #expect(await ServerIndex(folder: folder).items(["c"]).isEmpty)
    }
}
