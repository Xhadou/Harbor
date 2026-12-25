import Foundation
import SQLite3
import Testing
@testable import HarborKit

/// A local storage as WebKit writes it, in a Library folder of its own.
private final class OldLibrary {
    let folder = FileManager.default.temporaryDirectory.appending(path: "carry-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    let id = "app.harbor.test"
    private var db: OpaquePointer?

    var storage: URL { folder.appending(path: "WebKit/\(id)/WebsiteData/Default/aa/bb", directoryHint: .isDirectory) }
    var file: URL { storage.appending(path: "LocalStorage/localstorage.sqlite3") }

    init(origin: String = "tauri localhost") throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(origin.utf8).write(to: storage.appending(path: "origin"))
        sqlite3_open(file.path(percentEncoded: false), &db)
        sqlite3_exec(db, "PRAGMA journal_mode=WAL; CREATE TABLE ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB NOT NULL ON CONFLICT FAIL)", nil, nil, nil)
    }

    deinit { sqlite3_close(db); try? FileManager.default.removeItem(at: folder) }

    func set(_ key: String, _ value: String) {
        var s: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT INTO ItemTable VALUES (?, ?)", -1, &s, nil)
        let bytes = value.data(using: .utf16LittleEndian)!
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(s, 1, key, -1, copy)
        _ = bytes.withUnsafeBytes { sqlite3_bind_blob(s, 2, $0.baseAddress, Int32($0.count), copy) }
        #expect(sqlite3_step(s) == SQLITE_DONE)
        sqlite3_finalize(s)
    }
}

@Suite struct LocalStorageFileTests {
    @Test func readsWhatIsStillInTheLogWhileTheAppHasItOpen() throws {
        let old = try OldLibrary()
        old.set("harbor.search.recent.p1", #"["Amélie","千と千尋"]"#)
        old.set("harbor.tmdb.imdb.v3", "cache")
        let found = try #require(LocalStorageFile.find(library: old.folder, bundleId: old.id))
        let before = try snapshot(old)
        let read = try LocalStorageFile.read(found, wanted: CarryOver.wants)
        #expect(read == ["harbor.search.recent.p1": #"["Amélie","千と千尋"]"#])
        #expect(try snapshot(old) == before)
    }

    @Test func otherOriginsAndOtherAppsAreNotTakenForIt() throws {
        let player = try OldLibrary(origin: "https www.example.com")
        #expect(LocalStorageFile.find(library: player.folder, bundleId: player.id) == nil)
        let old = try OldLibrary()
        #expect(LocalStorageFile.find(library: old.folder, bundleId: "app.harbor.other") == nil)
    }

    @Test func aBrokenFileSaysSo() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("not a database, not at all, but long enough to be read as one".utf8).write(to: file)
        #expect(throws: LocalStorageFile.Failure.self) { try LocalStorageFile.read(file) { _ in true } }
    }

    /// Whether a sign-in may be put there without meeting another account's things.
    @Test func takesASignInOnlyForItsOwner() throws {
        let nobodys = try OldLibrary()
        #expect(OldApp.takes("ann", bundleId: nobodys.id, library: nobodys.folder))
        nobodys.set("harbor.account.away", #"["ann"]"#)
        #expect(!OldApp.takes("ann", bundleId: nobodys.id, library: nobodys.folder))
        #expect(OldApp.takes("bob", bundleId: nobodys.id, library: nobodys.folder))
        nobodys.set("harbor.sync.account", "ann")
        #expect(OldApp.takes("ann", bundleId: nobodys.id, library: nobodys.folder))
        nobodys.set("harbor.account.owner", "bob")
        #expect(!OldApp.takes("ann", bundleId: nobodys.id, library: nobodys.folder))
        #expect(OldApp.takes("bob", bundleId: nobodys.id, library: nobodys.folder))
        nobodys.set("harbor.account.change", #"{"from":"bob","to":"ann"}"#)
        #expect(!OldApp.takes("bob", bundleId: nobodys.id, library: nobodys.folder))
        #expect(OldApp.takes("ann", bundleId: "app.harbor.other", library: nobodys.folder))
    }

    private func snapshot(_ old: OldLibrary) throws -> [String: Data] {
        let folder = old.file.deletingLastPathComponent()
        return try Dictionary(uniqueKeysWithValues: FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
    }
}

@Suite struct CarryOverTests {
    private let store = MemoryStore()
    private let secrets = MemoryStore()

    private static let local: [String: String] = [
        "harbor.account.owner": "acct",
        "harbor.sync.idmap": #"{"p1":"sync-1","p2":"sync-2","k1":"sync-3","gone":"sync-9"}"#,
        "harbor.profiles.v1": """
            {"activeId":"p1","profiles":[
              {"id":"p1","name":"Ann","avatar":"/avatars/1.webp","color":"#112233","isPrimary":true,"passwordHash":"aaaa"},
              {"id":"p2","name":"Ben","color":"#445566","isPrimary":false,"settingsLinked":false,"shareStremioWith":"p1"},
              {"id":"k1","name":"Cat","color":"#778899","isPrimary":false,"kid":{"age":7,"curfewMinutes":60,"parentPinHash":"cccc"}}]}
            """,
    ]
    private static let session = #"{"token":"T","refresh":"R","user":{"id":"acct","username":"ann"}}"#

    private func carry(_ more: [String: String], secrets old: JSON.Object = JSON.Object(), file: JSON.Object? = nil, downloads: URL? = nil, library: URL? = nil) -> (CarryOver.Outcome, [String: Int]) {
        var c = CarryOver(OldApp(local: Self.local.merging(more) { $1 }, secrets: old, settingsFile: file), store: store, secrets: secrets, downloads: downloads, library: library)
        return (c.run(), c.taken)
    }

    private func json(_ key: String) throws -> JSON { try JSON(parsing: #require(store.string(key))) }

    @Test func theSessionAndTheVaultsKeyComeAlong() throws {
        let all: JSON.Object = [
            "harbor.theme-session.shared": .string(Self.session), "harbor.vault-key.v2.acct": "S0VZ", "harbor.vault-password.v1.acct": "V1JBUA==",
            "harbor.auth.p1": "stremio-key",
        ]
        #expect(carry(["harbor.session.v1.acct": #"{"id":"dev","signedInAt":5,"lastActive":6}"#,
                       "harbor.sync.session-order.acct": #"{"seen":{"dev":0,"tv":1},"next":2}"#], secrets: all).0 == .done)
        let account = HarborAccount(store: store, secrets: secrets)
        #expect(account.signedIn && !account.ended && account.username == "ann" && account.accountId == "acct")
        #expect(secrets.string("harborRefresh") == "R")
        #expect(secrets.string("vaultKey.acct") == "S0VZ" && secrets.string("passwordKey.acct") == "V1JBUA==")
        #expect(try json("sessionOrder.acct")["tv"]?.looseInt == 1)
        #expect(store.string("session.acct")?.contains("dev") == true)
        // The rest of its sign-ins are on the account; no secret is written outside `secrets`.
        #expect(Set(secrets.keys) == ["harborToken", "harborRefresh", "vaultKey.acct", "passwordKey.acct"])
        #expect(!store.keys.contains { store.string($0)?.contains("stremio-key") == true || store.string($0)?.contains(#""R""#) == true })
    }

    @Test func theProfilesAreThereBeforeTheAccountAnswers() {
        _ = carry([:])
        let list = HarborAccount(store: store, secrets: secrets).cachedRoster()
        #expect(list.map(\.syncId) == ["sync-1", "sync-2", "sync-3"])
        #expect(list[0].isPrimary && list[1].shareWith == "sync-1" && !list[1].settingsLinked)
        #expect(list[2].kid && list[2].curfewMinutes == 60 && list[2].age == 7)
    }

    @Test func anEndedSessionStaysEnded() {
        _ = carry(["harbor.account.ended": "1"], secrets: ["harbor.theme-session.shared": .string(Self.session)])
        #expect(HarborAccount(store: store, secrets: secrets).ended)
    }

    @Test func whatThisAppAlreadyHasIsNotOverwritten() throws {
        secrets.set("newer", for: "harborToken")
        store.set("acct", for: "harborUserId")
        store.set(#"["mine"]"#, for: "harbor.search.recent.sync-1")
        store.set(#"{"tt1":{"v":"tt1","u":"new","at":9}}"#, for: "sources.sync-1")
        DeviceSettings(store: store).write(["uiScale": 1.2])
        _ = carry([
            "harbor.search.recent.p1": #"["theirs"]"#, "harbor.search.recent.p2": #"["his"]"#,
            "harbor.settings.shared": #"{"uiScale":0.9,"downloadDir":"/tmp/x","tmdbKey":"SECRET","subtitleSize":3}"#,
            "harbor.playback-history.v1.p1": """
                {"tt1":{"savedAt":1,"bingeGroup":"g","actual":{"src":{"streamRef":{"addonName":"A"}}}},
                 "tt2|s1e2":{"savedAt":3,"bingeGroup":"g","actual":{"src":{"streamRef":{"addonName":"A"}}}}}
                """,
        ], secrets: ["harbor.theme-session.shared": .string(Self.session)])
        #expect(secrets.string("harborToken") == "newer" && secrets.string("harborRefresh") == nil)
        #expect(RecentSearches(store, profile: "sync-1").list == ["mine"])
        #expect(RecentSearches(store, profile: "sync-2").list == ["his"])
        let device = DeviceSettings(store: store).document()
        #expect(device["uiScale"]?.double == 1.2 && device["downloadDir"]?.string == "/tmp/x")
        // Keys and what the account holds are not this Mac's settings.
        #expect(device["tmdbKey"] == nil && device["subtitleSize"] == nil)
        let memory = SourceMemory(store)
        #expect(memory.get(profile: "sync-1", title: "tt1")?.url == "new")
        #expect(memory.get(profile: "sync-1", title: "tt2") == LastSource(videoId: "tt2:1:2", url: "", addon: "A", bingeGroup: "g"))
    }

    @Test func whatWasLearntStaysWithWhoTaughtIt() throws {
        func taught(_ id: String) -> String { #"{"events":[{"id":"\#(id)","kind":"open","ts":5}]}"# }
        // Before each profile had its own there was one for the Mac: the primary's, as the current app takes it.
        _ = carry(["harbor.discover.v1": taught("old"), "harbor.discover.v1.p2": taught("bens"), "harbor.voyage.v1": #"{"streak":3}"#,
                   "harbor.discover.surprise.hide-watched-movies.v1": "1", "harbor.localwatchlist.v1.p2": #"["tt5"]"#])
        #expect(TasteBook(store.string(TasteBook.key("sync-1"))).events.map(\.id) == ["old"])
        #expect(TasteBook(store.string(TasteBook.key("sync-2"))).events.map(\.id) == ["bens"])
        #expect(store.string(TasteBook.key("sync-3")) == nil)
        #expect(try json(VoyageBook.key("sync-1"))["streak"]?.looseInt == 3 && store.string(VoyageBook.key("sync-2")) == nil)
        #expect(store.string(SurprisePick.hidesKey) == "1")
        #expect(MyList(store.string(MyList.key("sync-2"))).has("tt5") && store.string(MyList.key("sync-1")) == nil)
    }

    @Test func anotherAccountsThingsStayBehind() {
        store.set("someone", for: "harborUserId")
        #expect(carry(["harbor.collections.v1": "[1]"], secrets: ["harbor.theme-session.shared": .string(Self.session)]).0 == .otherAccount)
        #expect(store.keys == ["harborUserId"] && secrets.keys.isEmpty)
    }

    @Test func aProfileIsAsLockedAsItWas() {
        let hash = pinHash("1234")
        _ = carry(["harbor.pin.v1.p1": #"{"seen":"x","pin":{"t":50,"v":"\#(hash)"}}"#, "harbor.pintries.v1": #"{"own:p1":{"wrong":6,"until":77}}"#])
        let pins = PinStore(store: store)
        #expect(pins.check("sync-1", "1234") && !pins.has("sync-2"))
        // Never stamped, still a PIN: any stamped one is newer.
        #expect(pins.entry(PinStore.parent("sync-3")) == SharedPin(t: 1, hash: "cccc"))
        #expect(store.string("pinTries.own.sync-1") == "6|77")
        // Taken off here since: not put back.
        let off = pins.clear("sync-1")
        _ = carry(["harbor.pin.v1.p1": #"{"seen":"x","pin":{"t":50,"v":"\#(hash)"}}"#])
        #expect(pins.entry("sync-1") == off)
    }

    @Test func switchedOffAddonsAndSavedOrdersLieWithTheSecrets() throws {
        let a = "https://a.example/key-1/manifest.json"
        _ = carry(["harbor.addons.disabled.p1": #"["\#(a)"]"#, "harbor.addons.disabled.p2": "[]",
                   "harbor.installed-addons.p1": #"[{"id":"a","transportUrl":"\#(a)","manifest":{"id":"a","name":"A","resources":["stream"]}},{"id":"b","transportUrl":"https://b.example/manifest.json"}]"#,
                   "harbor.addonOrderBackups": #"[{"at":1700000000000,"urls":["\#(a)"],"names":["A"],"items":[]}]"#])
        #expect(AddonSwitches.off(secrets, "sync-1") == [a] && AddonSwitches.off(secrets, "sync-2").isEmpty)
        let orders = AddonOrder.backups(secrets, "sync-2")
        #expect(orders.map(\.names) == [["A"]] && orders.first?.at == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(DeviceAddons.list(secrets, "sync-1").compactMap(AddonManager.urlOf) == [a, "https://b.example/manifest.json"] && DeviceAddons.list(secrets, "sync-2").isEmpty)
        #expect(!store.keys.contains { store.string($0)?.contains("key-1") == true })
    }

    @Test func collectionsPagesAndSearches() throws {
        let made = #"[{"id":"c1","name":"Mine","items":[{"id":"tt1","type":"movie","name":"One"}],"createdAt":1,"updatedAt":2}]"#
        _ = carry([
            "harbor.collections.v1": made, "harbor.collections.p2": made.replacingOccurrences(of: "Mine", with: "His"),
            "harbor.pagecollrows.v1": #"{"movies":["c1"]}"#, "harbor.pageRows.movies": #"{"order":["b","a"],"hidden":["c"],"renamed":{"a":"Mine"}}"#,
            "harbor.pinnedcatalogs.v1": #"[{"id":"k","source":"catalog","name":"Top","sections":["shows"],"params":{"base":"https://a.example","type":"series","id":"top"}}]"#,
            "harbor.newEpisodes.dismissed.p1": #"["tt1:1:2","tt1:1:3"]"#, "harbor.anime.detected.v2": #"["tt5","tt6"]"#,
        ])
        #expect(MyCollections(store, profile: "sync-1").all.map(\.name) == ["Mine"])
        #expect(MyCollections(store, profile: "sync-2").all.map(\.name) == ["His"])
        #expect(CollectionRows(store).ids(.movies, of: ["c1"]) == ["c1"])
        #expect(PageRows.load(store, page: "movies", profile: "sync-3") == PageRows(order: ["b", "a"], hidden: ["c"], renamed: ["a": "Mine"]))
        #expect(PinnedCatalogues(store).sections("k") == [.shows])
        #expect(NewEpisodes.dismissed(store, owner: "sync-1") == ["tt1:1:2", "tt1:1:3"])
        #expect(AnimeTitles(store).contains("tt6"))
    }

    @Test func whatSportsKept() throws {
        let team = #"{"leagues":["NBA"],"teams":[{"id":"1","leagueKey":"NBA","name":"Hawks"}],"home":{},"personalized":true}"#
        _ = carry([
            "harbor-sports-consent": #"{"version":1,"status":"accepted","acceptedAt":"2026-12-01T00:00:00.000Z"}"#,
            "harbor.sports.favourites.v1": #"{"leagues":["NFL"],"teams":[],"home":{},"personalized":true}"#, "harbor.sports.favourites.v1.p2": team,
            "harbor.sports.sources.v1": #"{"channels":{"NBA":["c1"]},"streams":{"g1":{"url":"https://a.example/t0ken.m3u8","kind":"hls","page":"","title":"","poster":""}}}"#,
        ])
        #expect(SportsStores(store, profile: "sync-1").consent == .accepted)
        #expect(SportsStores(store, profile: "sync-1").favourites().leagues == ["NFL"])
        #expect(SportsStores(store, profile: "sync-2").favourites().teams.map(\.name) == ["Hawks"])
        #expect(SportsSources(secrets).streams["g1"]?.url == "https://a.example/t0ken.m3u8" && SportsSources(secrets).channels == ["NBA": ["c1"]])
        #expect(!store.keys.contains { store.string($0)?.contains("t0ken") == true })
    }

    @Test func thisMacsSettingsPerProfile() {
        _ = carry([
            "harbor.settings.shared": #"{"uiScale":0.9,"audioDevice":"a"}"#, "harbor.settings.p2": #"{"uiScale":1.1,"audioDevice":"b"}"#,
            "harbor.settings.p1": #"{"uiScale":7}"#, "harbor.settings": #"{"uiLanguage":"fr"}"#, "harbor.mac.settings.showAll": "1",
        ])
        let device = DeviceSettings(store: store)
        #expect(device.document("sync-2")["uiScale"]?.double == 1.1)
        // p1 follows the shared ones; a document left from before it did is not read.
        #expect(device.document("sync-1")["uiScale"]?.double == 0.9)
        #expect(store.string("uiLanguage") == "fr" && store.string("settings.showMore") == "1")
    }

    @Test func theSettingsFileStandsInForAMissingStorage() {
        var c = CarryOver(OldApp(local: [:], settingsFile: ["uiScale": 0.8, "tmdbKey": "SECRET"]), store: store, secrets: secrets, downloads: nil)
        #expect(c.run() == .done)
        #expect(DeviceSettings(store: store).document() == ["uiScale": 0.8])
    }

    @Test func languagesPickedForAShow() {
        _ = carry(["harbor.player.prefs.v1": #"{"tt1":{"audioLang":"jpn","subLang":"English","updatedAt":5},"tt2":{"subsOff":true,"updatedAt":6},"tt3":{"rate":1.5,"updatedAt":7}}"#])
        let memory = TrackMemory(store)
        #expect(memory.get(profile: "sync-1", show: "tt1") == ShowTracks(text: "en", audio: "ja"))
        #expect(memory.get(profile: "sync-2", show: "tt2") == ShowTracks(text: offKey))
        #expect(memory.get(profile: "sync-1", show: "tt3") == ShowTracks(speed: 1.5))
    }

    @Test func subtitleLooksAndChoicesComeAlong() {
        store.set("[]", for: SavedLooks.key)
        _ = carry([SavedLooks.key: #"[{"id":"a","name":"A","values":{}}]"#, SubtitleMemory.key: #"{"tt1||":{"source":"https://s.example/1.srt","updatedAt":5}}"#])
        #expect(SavedLooks(store).all.isEmpty)
        #expect(SubtitleMemory(store).get(SubtitleMemory.media("tt1", season: nil, episode: nil))?.string("source") == "https://s.example/1.srt")
        #expect(CarryOver.wants(SyncSaved.key))
    }

    @Test func whatEpisodesAndSeasonsWereWatchedFromComesAlong() {
        let now = nowMs()
        _ = carry(["harbor.playback-history.v1.p1": #"{"tt1|s1e2":{"savedAt":\#(now),"addonId":"a","url":"https://x.example/key/1","releaseGroup":"ntb"},"local:1":{"savedAt":\#(now),"url":"file:///m/a.mkv"}}"#,
                   "harbor.playback-online-source.v1.p1": #"{"tt1":{"savedAt":\#(now),"addonId":"a","bingeGroup":"g"}}"#,
                   "harbor.season-lock.v1": #"{"tt1|s1":{"savedAt":\#(now),"addonId":"a","bingeGroup":"s"}}"#])
        let h = SourceHistory(store)
        #expect(h.played(profile: "sync-1", title: "tt1", season: 1, episode: 2)?.releaseGroup == "ntb")
        #expect(h.last(profile: "sync-1", title: "tt1")?.bingeGroup == "g" && h.season(title: "tt1", 1)?.bingeGroup == "s")
        #expect(!store.keys.contains { store.string($0)!.contains("key/1") } && CarryOver.wants("harbor.season-lock.v1"))
    }

    @Test func theNewestSourceOfATitleWins() {
        _ = carry(["harbor.playback-history.v1.p1": """
            {"kitsu:7|s1e3":{"savedAt":9,"bingeGroup":"new","actualByProfile":{"p1":{"actual":{"src":{"streamRef":{"addonName":"A"}}}}}},
             "kitsu:7|s1e2":{"savedAt":4,"bingeGroup":"old","actual":{"src":{"streamRef":{"addonName":"A"}}}},
             "local:1":{"savedAt":1,"url":"file:///m/a.mkv"},"tt8":{"savedAt":1,"addonId":"x"}}
            """])
        let memory = SourceMemory(store)
        #expect(memory.get(profile: "sync-1", title: "kitsu:7") == LastSource(videoId: "kitsu:7:3", url: "", addon: "A", bingeGroup: "new"))
        #expect(memory.get(profile: "sync-1", title: "local:1")?.url == "file:///m/a.mkv")
        #expect(memory.get(profile: "sync-1", title: "tt8") == nil)
    }

    @Test func queueLayoutDownloadsAndTheRest() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "downloads.json")
        let taken = carry([
            "harbor.queue.v2.profile.p1": #"{"items":[{"id":"q","meta":{"id":"tt1","type":"series","name":"S","genres":["Drama"]},"episode":{"season":1,"episode":2,"name":"E"},"addedAt":1}],"history":[{"id":"h","meta":{"id":"tt2","type":"movie","name":"Done"},"addedAt":1,"finishedAt":77}],"shows":[{"id":"s","meta":{"id":"tmdb:tv:3","type":"series","name":"Followed"},"imdbId":"tt3","enabledAt":5,"checkedAt":6,"handled":["1:1"]}],"resumeItemId":"q","sleepAtEnd":false}"#,
            "harbor.player.chrome.profiles.v1": #"{"profiles":[{"id":"x","name":"X","config":{"controls":[{"id":"clock"}],"options":{"timeFormat":"24h"}}}],"active":{"default":"x"}}"#,
            "harbor.downloads.v1": """
                [{"id":"d1","metaId":"tt1","title":"S","subtitle":"E","season":1,"episode":2,"url":"https://a.example/f","path":"/m/f.mkv","status":"done","receivedBytes":5,"totalBytes":5,"startedAt":1},
                 {"id":"d2","metaId":"tt2","title":"M","season":null,"episode":null,"url":"x","torrentInfoHash":"abc","torrentFileIdx":0,"path":"/m/m.mkv","status":"downloading","receivedBytes":1,"totalBytes":null,"startedAt":2},
                 {"id":"d3","metaId":"tt3","title":"N","url":"x","path":"/m/n.mkv","status":"canceled","receivedBytes":0,"startedAt":2}]
                """,
            "harbor.together.name": "Annie", "harbor.together.clientId": "cid", "harbor.hero-muted.v1": "0",
            "harbor.curfew.k1": #"{"date":"2026-12-22","seconds":120,"unlocked":false}"#, "harbor.mal.rewatch-done.v1.p1": #"{"kitsu:7":12,"tt1":3}"#,
        ], downloads: file).1
        let queue = WatchQueue.State(try json("queue.sync-1"))
        #expect(queue.resumeItem?.id == queue.items[0].id && queue.history.map(\.at) == [77] && queue.history[0].item.titleId == "tt2")
        #expect(queue.shows.count == 1 && queue.shows[0].matches(["tt3"]) && queue.shows[0].since == 5 && queue.shows[0].checkedAt == 6 && queue.shows[0].handled == ["1:1"])
        let item = queue.items[0].json
        #expect(item["video"]?["id"]?.string == "tt1:1:2" && item["genres"]?[0]?.string == "Drama")
        #expect(try json("player.layouts.sync-2")["profiles"]?[0]?["config"]?["options"]?["timeFormat"]?.string == "24h")
        let list = try #require(JSON(parsing: Data(contentsOf: file)).array)
        #expect(list.map { $0["status"]?.string } == ["done", "interrupted"])
        #expect(list[0]["videoId"]?.string == "tt1:1:2" && list[1]["source"]?["infoHash"]?.string == "abc" && list[1]["type"]?.string == "movie")
        #expect(store.string("harbor.together.name.sync-1") == "Annie" && store.string("harbor.together.clientId") == "cid" && store.string("hero.muted") == "0")
        #expect(store.string("curfew.sync-3") == "2026-12-22|120|false")
        #expect(FinishedEpisodes(store).finishedAt(FinishedEpisodes.key(profile: "sync-1", tracker: "Mal", kitsu: 7)) == 12)
        #expect(taken["downloads"] == 2)
    }

    private static let servers = """
        [{"id":"c1","profileId":"p1","provider":"plex","name":"Den","origin":"https://den.example:32400","userId":"u","enabled":true,"priority":0,
          "refreshInterval":"weekly","remoteBitrateKbps":8000,"enabledLibraryIds":["2"],"lastSyncAt":5,"lastSyncResult":{"ok":true,"message":"","at":5},"later":{"x":1}},
         {"id":"c2","profileId":"p2","provider":"jellyfin","name":"Attic","origin":"http://192.168.1.4:8096","userId":"v"},
         {"id":"c3","profileId":"nobody","provider":"emby","name":"Old","origin":"http://192.168.1.5:8096","userId":"w"}]
        """

    @Test func homeServersStaySignedIn() throws {
        let tokens: JSON.Object = [
            "harbor.media-server.token.v1.p1.c1": "TOKEN-1", "harbor.media-server.token.v1.nobody.c3": "TOKEN-3", "harbor.plex-auth.device.v1.p1": "device-1",
        ]
        let taken = carry(["harbor.media-server.connections.v1": Self.servers], secrets: tokens).1
        let mine = ServerConnections(store: store, secrets: secrets)
        let den = try #require(mine.of("sync-1").first), attic = try #require(mine.of("sync-2").first)
        #expect(den.name == "Den" && den.provider == .plex && den.libraries == ["2"] && den.quality == .from(legacyKbps: 8000) && den.every == (7, .days))
        #expect(mine.token(den) == "TOKEN-1")
        // Its list wasn't carried, so it is read again at once.
        #expect(den.syncDue(now: 6) && den.lastSync == nil)
        // A field from a later version stays; one without a token is there to be signed in to again.
        #expect(den.document["later"]?["x"]?.int == 1)
        #expect(attic.origin == "http://192.168.1.4:8096" && mine.token(attic) == nil)
        #expect(taken["home servers"] == 2 && taken["home server sign-ins"] == 2)
        #expect(secrets.string("plex-auth.device.v1.sync-1") == "device-1" && secrets.keys.count == 2)
        #expect(!store.keys.contains { store.string($0)?.contains("TOKEN") == true })
    }

    @Test func serversConnectedHereAreNotMixedWithTheOldOnes() {
        let mine = ServerConnections(store: store, secrets: secrets)
        mine.save(ServerConnection(id: "n", profile: "sync-1", provider: .emby, name: "New", origin: "https://new.example", userId: "u", priority: 0), token: "NEW")
        _ = carry(["harbor.media-server.connections.v1": Self.servers], secrets: ["harbor.media-server.token.v1.p1.c1": "TOKEN-1"])
        #expect(mine.of("sync-1").map(\.name) == ["New"] && mine.of("sync-2").isEmpty)
        #expect(!secrets.keys.contains { secrets.string($0) == "TOKEN-1" })
    }

    @Test func theLocalLibraryAsFarAsItCanBeRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "local-library.json")
        let old = [
            "harbor.library.local.v1": """
                [{"id":"local-1","path":"/m/Heat.1995.mkv","filename":"Heat.1995.mkv","title":"Heat","year":1995,"type":"movie","tmdbId":949,"imdbId":"tt0113277","addedAt":5,"folder":"/m"},
                 {"id":"local-2","path":"/m/Gone.mkv","filename":"Gone.mkv","title":"Gone","year":null,"type":"movie","addedAt":6,"folder":"/m"},
                 {"id":"local-3","title":"no path"}]
                """,
            "harbor.library.local.removed.v1": #"["/m/Gone.mkv"]"#,
        ]
        #expect(carry(old, library: file).1["local files"] == 1)
        let l = try #require(await LocalLibraryStore(file: file).load())
        #expect(l.files.map(\.title) == ["Heat"] && l.files[0].id == "local-1" && l.files[0].imdbId == "tt0113277" && l.folders.map(\.path) == ["/m"])
        #expect(l.removed == ["/m/Gone.mkv"])
        // A library made here is left alone.
        #expect(carry(["harbor.library.local.removed.v1": #"["/m/Heat.1995.mkv"]"#], library: file).1["local files"] == nil)
        #expect(await LocalLibraryStore(file: file).load() == l)
    }

    /// Usually all that is left of it there: its list is in a database only a web view reads.
    @Test func whatWasTakenOffTheLocalLibraryStaysOff() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "local-library.json")
        _ = carry(["harbor.library.local.removed.v1": #"["/m/Gone.mkv"]"#], library: file)
        var l = try #require(await LocalLibraryStore(file: file).load())
        #expect(l.files.isEmpty && l.add([LocalFile(path: "/m/Gone.mkv", filename: "Gone.mkv", title: "Gone", type: .movie, addedAt: 1)]) == 0)
    }
}

@Suite struct FirstRunTests {
    private let store = MemoryStore()

    @Test func onlyTheAppInItsPlaceTakesOver() {
        #expect(FirstRun.source(bundleId: "app.harbor.mac", environment: [:]) == "app.harbor.mac")
        #expect(FirstRun.source(bundleId: "app.harbor.mac.native", environment: [:]) == nil)
        #expect(FirstRun.source(bundleId: "app.harbor.x", environment: ["HARBOR_CARRY_FROM": "app.harbor.y"]) == "app.harbor.y")
        #expect(FirstRun.source(bundleId: "app.harbor.x", environment: ["HARBOR_CARRY_FROM": "com.other"]) == nil)
    }

    @Test func itHappensOnce() {
        var reads = 0
        for _ in 0..<2 { FirstRun.carry(store: store, secrets: MemoryStore(), downloads: nil) { reads += 1; return OldApp(local: ["harbor.together.clientId": "a"]) } }
        #expect(reads == 1 && store.string("harbor.together.clientId") == "a")
    }

    @Test func anUnreadableStorageIsTriedAgainButNotForever() {
        var reads = 0
        for _ in 0..<6 { FirstRun.carry(store: store, secrets: MemoryStore(), downloads: nil) { reads += 1; throw OldApp.Failure.storage(LocalStorageFile.Failure.changing) } }
        #expect(reads == FirstRun.tries)
    }

    @Test func aMacWithoutTheOldAppIsLeftAlone() throws {
        let nowhere = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(FirstRun.carry(store: store, secrets: MemoryStore(), downloads: nil) { try OldApp.read(bundleId: "app.harbor.never", library: nowhere) } == nil)
        #expect(store.keys == ["carriedOver"])
    }
}

extension CarryOverTests {
    @Test func whatSavesItselfAndWhatIsNotAskedAgain() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let more = [
            "harbor.auto-download.v1": #"[{"id":"tt1","title":"One","type":"series","addedAt":5,"allowP2p":true,"maxHeight":null,"stop":{"kind":"count","value":3,"from":1},"lastCheckedAt":null,"lastGrabbed":"S1E2","grabbedCount":2,"grabbedKeys":["tt1:S1E1"],"nextAirDate":null,"imdbId":"tt1","lastError":null},{"title":"no id"}]"#,
            "harbor.advisory.ignored.v1": #"["tt9"]"#, "harbor.player.skipExitConfirm": "1", "harbor.onboarding": #"{"onboarded":true,"nudges":{}}"#,
        ]
        _ = carry(more, downloads: folder.appending(path: "downloads.json"))
        let list = try JSONDecoder().decode([AutoSeries].self, from: Data(contentsOf: folder.appending(path: AutoSeries.file)))
        #expect(list.count == 1 && list[0].allowP2p && list[0].stop == .init(.count, value: 3, from: 1) && list[0].grabbedCount == 2)
        #expect(store.string("harbor.advisory.ignored.v1") == #"["tt9"]"# && store.string("advisory.asked") != nil && store.string("harbor.player.skipExitConfirm") == "1")
    }

    @Test func aNewInstallIsStillAsked() {
        _ = carry(["harbor.onboarding": #"{"onboarded":false,"nudges":{"content-advisory":false}}"#])
        #expect(store.string("advisory.asked") == nil)
    }

    @Test func badgesAwardIconsHiddenEpisodesAndTipsComeAlongOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = [
            StreamBadges.key: #"{"enabled":true,"overrides":{},"packs":[],"rules":[{"id":"r","name":"R","pattern":"x"}]}"#, AwardIconPacks.key: #"{"active":"a"}"#,
            "harbor.hiddenepisodes.v1.p1": #"["tt1:1:2"]"#, "harbor.onboarding": #"{"onboarded":true}"#, "harbor.announce.seen": "n1",
            "harbor.update.channel.v1": #"{"channel":"beta","normal":"beta"}"#,
        ]
        let library = folder.appending(path: "local.json")
        #expect(carry(old, library: library).1["badges and award icons"] == 2)
        #expect(try String(contentsOf: folder.appending(path: "stream-badges.json"), encoding: .utf8) == old[StreamBadges.key])
        #expect(store.string(HiddenEpisodes.key("sync-1")) == #"["tt1:1:2"]"#)
        #expect(Tips(store).setUp && store.string(Announcement.seenKey) == "n1" && UpdateChannel.beta(store) == true)
        // What was made here since stays.
        try Data("{}".utf8).write(to: folder.appending(path: "stream-badges.json"))
        #expect(carry(old, library: library).1["badges and award icons"] == nil)
        #expect(try String(contentsOf: folder.appending(path: "stream-badges.json"), encoding: .utf8) == "{}")
    }
}
