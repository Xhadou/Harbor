import Foundation
import Testing
@testable import HarborKit

/// Checked against files `src/lib/backup.ts` made (scripts/native-backup-goldens.mjs), which also restores the one made here.
struct BackupFileTests {
    let fx: JSON
    let pass: String
    init() throws {
        fx = try fixture("backup-files")
        pass = fx["passphrase"]!.string!
    }

    private func file(_ name: String) throws -> BackupFile { try BackupFile(parsing: fx["files"]![name]!.string!) }

    private let ada = person("sync-a", primary: true), ben = person("sync-b", linked: false)

    private static func person(_ id: String, primary: Bool = false, linked: Bool = true) -> Profile {
        var p = parseRoster(["profiles": [["syncId": .string(id), "name": .string(id), "isPrimary": .bool(primary)]]])[0]
        p.settingsLinked = linked
        return p
    }

    // MARK: The format

    @Test func partsAsThere() {
        for (key, part) in fx["sections"]!.object! { #expect(BackupSection.of(key).rawValue == part.string, "\(key)") }
    }

    @Test func refusesWhatIsNotOne() {
        for (text, says) in fx["problems"]!.object! {
            #expect(throws: BackupFile.Problem(rawValue: says.string!)!, "\(text)") { try BackupFile(parsing: text) }
        }
    }

    @Test func opensOnlyWithItsPassphrase() throws {
        let f = try file("everything")
        #expect(f.data["harbor.trakt.session.v1.p_aaaa1111_bbbb11"] == nil)
        #expect(throws: SealedEntries.WrongPassphrase.self) { try f.opened("another one") }
        // Typed on a system that writes é as two characters.
        let open = try f.opened(pass.decomposedStringWithCanonicalMapping)
        #expect(open.data["harbor.trakt.session.v1.p_aaaa1111_bbbb11"]?.contains("trakt-of-ada") == true)
        #expect(open.sealed == nil)
    }

    // MARK: Restoring theirs

    @Test func thePrimaryGetsEveryonesPart() throws {
        let shares = BackupShare.of(try file("everything").opened(pass), active: ada, profiles: [ada, ben])
        #expect(shares.map(\.profile) == ["sync-a", "sync-b"])
        let a = shares[0], b = shares[1]
        #expect(a.settings["subFontSize"] == 41); #expect(a.settings["mpvQuality"] == "quality"); #expect(a.settings["aFieldNobodyKnows"] == nil)
        #expect(a.arranged["homeRows"] == ["order": ["x"], "hidden": []])
        #expect(a.sealed == ["tmdbKey": "tmdb-of-ada", "rdKey": "rd-of-ada"])
        #expect(a.signins["harbor.trakt.session.v1"]?.contains("trakt-of-ada") == true)
        #expect(a.signins["harbor.iptv.playlists.v1"]?.contains("password-of-ada") == true)
        // In the order they were arranged in.
        #expect(a.addons.map { AddonManager.idOf($0) } == ["org.two", "org.one"])
        #expect(a.lists.map(\.kept.name) == ["cw", "episodes", "watchedAt", "titles"])
        #expect(b.settings["subFontSize"] == 22)
        #expect(b.sealed == ["tmdbKey": "tmdb-of-ben"])
        #expect(b.signins["harbor.trakt.session.v1"]?.contains("trakt-of-ben") == true)
        #expect(b.signins["harbor.iptv.playlists.v1"] == nil)
        #expect(b.lists.map(\.kept.name) == ["movies", "titles"])
        #expect(b.addons.isEmpty)
    }

    @Test func anotherProfileGetsOnlyItsOwn() throws {
        let f = try file("everything").opened(pass)
        let shares = BackupShare.of(f, active: ben, profiles: [ada, ben])
        #expect(shares.map(\.profile) == ["sync-b"])
        #expect(shares[0].sealed == ["tmdbKey": "tmdb-of-ben"])
        // Someone the file doesn't know: what the profile that was on had.
        let new = Self.person("sync-new")
        let share = BackupShare.of(f, active: new, profiles: [ada, ben, new])
        #expect(share.map(\.profile) == ["sync-new"])
        #expect(share[0].settings["subFontSize"] == 41); #expect(share[0].sealed["tmdbKey"] == "tmdb-of-ada")
    }

    @Test func withoutProfilesItAllGoesToWhoeverIsOn() throws {
        let shares = BackupShare.of(try file("noProfiles").opened(pass), active: ben, profiles: [ada, ben])
        #expect(shares.map(\.profile) == ["sync-b"])
        #expect(shares[0].settings["subFontSize"] == 41)
        #expect(shares[0].addons.count == 2)
        #expect(BackupShare.of(try file("onlySettings"), active: ada, profiles: [ada])[0].settings["subFontSize"] == 41)
    }

    @Test func theOldestFilesHoldKeysInTheOpen() throws {
        let f = try file("old")
        #expect(f.sections == nil); #expect(f.sealed == nil)
        let a = BackupShare.of(f, active: ada, profiles: [ada, ben])[0]
        #expect(a.sealed == ["tmdbKey": "tmdb-in-the-open"])
        #expect(a.settings["tmdbKey"] == nil)
    }

    @Test func thisMacsPart() throws {
        let store = MemoryStore(), secrets = MemoryStore()
        store.set("[\"mine\"]", for: "harbor.search.recent.sync-b")
        for s in BackupShare.of(try file("before"), active: ada, profiles: [ada, ben]) { s.keep(store: store, secrets: secrets) }
        #expect(store.string("harbor.search.recent.sync-a") == "[\"a query\"]")
        #expect(store.string("harbor.search.recent.sync-b") == "[\"mine\"]")
        #expect(store.string("harbor.together.name.sync-a") == "Ada at home")
        #expect(secrets.string(AddonSwitches.key("sync-a")) == "[\"https://one.example.org/manifest.json\"]")
        // Neither the roster nor the account's key came along.
        #expect(store.string("roster") == nil)
        #expect(!secrets.keys.contains { $0.hasPrefix("vaultKey") })
    }

    // MARK: Onto the account

    @Test func nothingNewerIsLost() async throws {
        let (_, _, service, vault) = unlockedVault(now: { 1_800_000_000_000 })
        func edit(_ section: String, _ change: @escaping @Sendable (inout JSON.Object) -> Void) async throws {
            _ = try await vault.editSealedIf("sync-a", section) { change(&$0); return true }
        }
        try await edit("sealed.watching") { n in
            n["cw"] = keyedWith(nil, key: "tt0000001", t: 1_799_000_000_000, value: ["t": 1_799_000_000_000, "timeOffset": 9])
            n["cw"] = keyedWith(n["cw"], key: "tt0000008", t: 5, value: ["t": 5])
        }
        try await edit("sealed.watched") { n in
            n["episodes"] = keyedWith(nil, key: "tt0000003:1:2", t: 1_799_000_000_000, value: nil)
            n["unwatched"] = keyedWith(nil, key: "tt0000003:1:1", t: 1_799_000_000_000, value: .null, set: true)
        }
        let share = BackupShare.of(try file("everything").opened(pass), active: ada, profiles: [ada, ben])[0]
        #expect(try await vault.restore(share, titles: true, alike: ["sync-a"]))
        let watching = await vault.open("sync-a", "sealed.watching"), watched = await vault.open("sync-a", "sealed.watched")
        #expect(watching?["cw"]?["items"]?["tt0000001"]?["v"]?["timeOffset"] == 9)
        #expect(watching?["cw"]?["items"]?["tt0000008"] != nil)
        #expect(Set(storeItems(watched, "episodes").map(\.key)) == ["tt0000003:1:1", "tt0000003:1:2"])
        #expect(storeItems(watched, "unwatched").isEmpty)
        #expect(storeItems(await vault.open("sync-a", "sealed.library"), "titles").map(\.key) == ["tt0000001"])
        #expect(await vault.sealedSetting("sync-a", "tmdbKey") == "tmdb-of-ada")
        #expect(await vault.signins("sync-a")["harbor.trakt.session.v1"]?.v?.contains("trakt-of-ada") == true)
        #expect(service.value("sync-a:home") == ["order": ["x"], "hidden": []])
        // Again: nothing is left to change.
        service.clearWrites()
        #expect(try await vault.restore(share, titles: true, alike: ["sync-a"]))
        #expect(!service.writes.contains { $0.contains("sealed.watch") || $0.contains("sealed.library") })
    }

    @Test func aRestoreSaysWhetherItHadBegun() async throws {
        let share = BackupShare.of(try file("everything").opened(pass), active: ada, profiles: [ada, ben])[0]
        for (saves, begun) in [(0, false), (1, true), (3, true)] {
            let store = MemoryStore(), secrets = MemoryStore()
            store.set("acct", for: "harborUserId")
            secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.acct")
            let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
            let vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: Leaving(after: saves))
            do { _ = try await vault.restore(share, titles: true, alike: ["sync-a"]); Issue.record("it went through") } catch { #expect((error is BackupInterrupted) == begun, "\(saves)") }
        }
    }

    /// A service that is gone after so many saves.
    private final class Leaving: SyncDocs {
        let inner = FakeService(), left: Locked<Int>
        init(after n: Int) { left = Locked(n) }
        func state() async throws -> [JSON] { try await inner.state() }
        func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
            guard left.withLock({ $0 -= 1; return $0 >= 0 }) else { throw Unreachable() }
            return try await inner.push(key, baseRev: baseRev, value: value)
        }
    }

    // MARK: Ours

    private static let playlists = """
    [{"id":"m1","name":"Open","url":"https://lists.example.org/open.m3u","kind":"m3u"},{"id":"x1","name":"Closed","url":"https://x.example.org/get.php","kind":"xtream",\
    "xtream":{"server":"https://x.example.org","username":"nat","password":"password-native"}}]
    """

    private func ours() async throws -> (parts: BackupParts, store: MemoryStore, secrets: MemoryStore) {
        let store = MemoryStore(), secrets = MemoryStore()
        store.set("[\"a query\"]", for: "harbor.search.recent.sync-a")
        store.set(#"{"tt0000005":{"a":"en","t":"off","at":7},"tt0000006":{"t":"de","at":8}}"#, for: "tracks.sync-a")
        store.set(#"{"items":[{"type":"series","id":"tt0000004","name":"Queued","poster":"https://p.example.org/4.jpg","background":null,"genres":["Drama"],"video":{"id":"tt0000004:1:2","title":"Two","season":1,"episode":2,"thumbnail":null}}],"history":[{"type":"series","id":"tt0000004","name":"Queued","poster":"https://p.example.org/4.jpg","background":null,"genres":["Drama"],"video":{"id":"tt0000004:1:2","title":"Two","season":1,"episode":2,"thumbnail":null},"at":9}],"shows":[{"type":"series","id":"tt0000005","name":"Followed","poster":null,"background":null,"genres":[],"runtime":null,"imdbId":"tt0000005","since":3,"checkedAt":4,"handled":["1:2"]}],"resume":"tt0000004:1:2"}"#, for: "queue.sync-a")
        store.set("tt0000007\ntt0000008", for: "newEpisodesDismissed.sync-a")
        secrets.set("[\"https://two.example.org/manifest.json\"]", for: AddonSwitches.key("sync-a"))
        secrets.set("never", for: "vaultKey.acct"); secrets.set("never", for: "harborToken")
        func addon(_ id: String, _ name: String) -> JSON.Object {
            ["transportUrl": .string("https://\(id).example.org/manifest.json"), "manifest": ["id": .string("org.\(id)"), "name": .string(name), "version": "1.0.0", "types": ["movie"], "resources": ["stream"], "catalogs": []]]
        }
        let parts = BackupParts(
            settings: ["subFontSize": 47, "mpvQuality": "quality"], arranged: ["homeRows": ["order": ["a"], "hidden": ["b"]]], sealed: ["tmdbKey": "tmdb-native"],
            signins: ["harbor.trakt.session.v1": #"{"accessToken":"trakt-native","refreshToken":"r","expiresAt":1,"username":"nat"}"#, BackupFile.playlists: Self.playlists],
            library: ["titles": keyedWith(nil, key: "tt0000001", t: 1_690_000_000_000, value: ["id": "tt0000001", "type": "movie", "name": "A film", "addedAt": 1_690_000_000_000])],
            watching: ["cw": keyedWith(nil, key: "tt0000001", t: 1_695_000_000_000, value: ["id": "tt0000001", "t": 1_695_000_000_000, "timeOffset": 60000])],
            watched: ["episodes": keyedWith(nil, key: "tt0000003:1:1", t: 1_694_000_000_000, value: .null, set: true),
                      "watchedAt": keyedWith(nil, key: "tt0000003:1:1", t: 1_694_000_000_000, value: 1_694_000_000_000)],
            addons: [addon("one", "One"), addon("two", "Two")])
        return (parts, store, secrets)
    }

    private func entries() async throws -> [String: String] {
        let (parts, store, secrets) = try await ours()
        return BackupMaker.entries(parts, profile: "sync-a", store: store, secrets: secrets, now: 1_760_000_000_000)
    }

    /// A playlist whose address holds a password is treated like a sign-in, whatever kind it says it is.
    @Test(arguments: [
        #"{"id":"p","kind":"m3u","url":"https://x.example.org/get.php?username=nat&PASSWORD=hidden-1&type=m3u"}"#,
        #"{"id":"p","kind":"m3u","url":"https://nat:hidden-1@x.example.org/list.m3u"}"#,
        #"{"id":"p","kind":"m3u","url":"https://x.example.org/a.m3u","epgUrl":"https://x.example.org/xmltv.php?password=hidden-1"}"#,
    ])
    func passwordInAnAddress(_ playlist: String) throws {
        let open = #"{"id":"o","kind":"m3u","url":"https://o.example.org/a.m3u?password=&x=a:b@c"}"#
        let key = BackupFile.playlists + ".someone", entries = [key: "[\(open),\(playlist)]"]
        #expect(BackupFile.parts(entries) == [.iptv, .iptvCredentials])
        let plain = try BackupFile.make(entries, wanted: [.iptv], passphrase: nil, app: "2.0.0")
        #expect(!plain.text.contains("hidden-1") && plain.data[key]?.contains("o.example.org") == true)
        #expect(throws: BackupFile.PassphraseNeeded.self) { try BackupFile.make(entries, wanted: [.iptv, .iptvCredentials], passphrase: nil, app: "2.0.0") }
        let sealed = try BackupFile.make(entries, wanted: [.iptv, .iptvCredentials], passphrase: pass, app: "2.0.0")
        #expect(!sealed.text.contains("hidden-1"))
        #expect(try sealed.opened(pass).data == entries)
    }

    /// The file the script restores with the current app is still the one this app makes.
    @Test func theCurrentAppRestoresThis() async throws {
        let entries = try await entries()
        let here = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures/backup-native.json")
        if ProcessInfo.processInfo.environment["HARBOR_WRITE_FIXTURES"] != nil {
            let made = try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: pass, app: "2.0.0", now: Date(timeIntervalSince1970: 1_760_000_000))
            try JSON.object(["passphrase": .string(pass), "file": .string(made.text)]).data.write(to: here)
        }
        let kept = try JSON(parsing: Data(contentsOf: here))
        let opened = try BackupFile(parsing: kept["file"]!.string!).opened(pass)
        #expect(opened.data == entries)
    }

    @Test func comesBackAsItWas() async throws {
        let entries = try await entries()
        let made = try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: pass, app: "2.0.0")
        let shares = BackupShare.of(try BackupFile(parsing: made.text).opened(pass), active: ada, profiles: [ada, ben])
        let s = try #require(shares.first)
        #expect(shares.count == 1)
        #expect(made.exportedAt.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z/) != nil)
        #expect(made.savedAt.map { abs($0.timeIntervalSinceNow) < 60 } == true)
        #expect(try file("usual").savedAt == Date(timeIntervalSince1970: 1_767_323_045))
        #expect(s.settings["subFontSize"] == 47); #expect(s.sealed == ["tmdbKey": "tmdb-native"]); #expect(s.arranged["homeRows"] == ["order": ["a"], "hidden": ["b"]])
        #expect(s.signins[BackupFile.playlists] == Self.playlists)
        let (_, from, _) = try await ours()
        let store = MemoryStore(), secrets = MemoryStore()
        s.keep(store: store, secrets: secrets)
        for k in ["harbor.search.recent.sync-a", "tracks.sync-a", "newEpisodesDismissed.sync-a"] {
            #expect(try store.string(k).map(normal) == from.string(k).map(normal), "\(k)")
        }
        let queue = WatchQueue(store: store, profile: "sync-a").state
        #expect(queue == WatchQueue(store: from, profile: "sync-a").state && queue.resumeItem != nil && queue.history.count == 1 && queue.shows.count == 1)
    }

    @Test func whatWasWatchedFromComesBackBesideNewer() async throws {
        let (parts, store, secrets) = try await ours()
        var s = PlayedSource(); s.addonId = "a"; s.bingeGroup = "old"
        SourceHistory(store).note(s, profile: "sync-a", title: "tt1", season: 1, episode: 2, locks: true)
        let made = try BackupFile.make(BackupMaker.entries(parts, profile: "sync-a", store: store, secrets: secrets), wanted: BackupSection.allCases, passphrase: pass, app: "2.0.0")
        let share = try #require(BackupShare.of(try BackupFile(parsing: made.text).opened(pass), active: ada, profiles: [ada, ben]).first)
        let there = MemoryStore(), h = SourceHistory(there)
        s.bingeGroup = "other"
        h.note(s, profile: "sync-a", title: "tt2", season: 1, episode: 1, locks: true)
        share.keep(store: there, secrets: MemoryStore())
        #expect(h.played(profile: "sync-a", title: "tt1", season: 1, episode: 2)?.bingeGroup == "old" && h.last(profile: "sync-a", title: "tt1")?.bingeGroup == "old")
        #expect(h.season(title: "tt1", 1)?.bingeGroup == "old" && h.season(title: "tt2", 1)?.bingeGroup == "other" && h.last(profile: "sync-a", title: "tt2") != nil)
    }

    @Test func whatDiscoverLearntComesBack() async throws {
        let (parts, from, secrets) = try await ours()
        let taste = #"{"events":[{"id":"tt1","kind":"open","ts":5}]}"#, voyage = #"{"streak":2}"#
        from.set(taste, for: TasteBook.key("sync-a"))
        from.set(voyage, for: VoyageBook.key("sync-a"))
        from.set("1", for: SurprisePick.hidesKey)
        from.set(#"[{"id":"tt9","addedAt":4}]"#, for: MyList.key("sync-a"))
        let entries = BackupMaker.entries(parts, profile: "sync-a", store: from, secrets: secrets, now: 1_760_000_000_000)
        #expect(entries["harbor.discover.v1.\(BackupMaker.me)"] == taste && entries["harbor.voyage.v1"] == voyage)
        let made = try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: pass, app: "2.0.0"), to = MemoryStore()
        BackupShare.of(try BackupFile(parsing: made.text).opened(pass), active: ada, profiles: [ada, ben])[0].keep(store: to, secrets: MemoryStore())
        #expect(try to.string(TasteBook.key("sync-a")).map(normal) == normal(taste))
        #expect(try to.string(VoyageBook.key("sync-a")).map(normal) == normal(voyage))
        #expect(to.string(SurprisePick.hidesKey) == "1" && MyList(to.string(MyList.key("sync-a"))).has("tt9"))
    }

    /// An addon's address with a key in it, and a webhook: in the file only behind the passphrase, wherever they are stored.
    @Test func addressesWithKeysNeedThePassphrase() throws {
        let at = "https://addon.example.org/debrid=hidden-key", plain = "https://open.example.org"
        let entries = [
            "harbor.settings": #"{"subFontSize":41,"webhooks":{"discordUrl":"https://discord.example/hidden-hook","telegramUrl":"","desktopEnabled":true}}"#,
            "harbor.installed-addons.default": #"[{"id":"a","transportUrl":"\#(at)/manifest.json"},{"id":"b","transportUrl":"\#(plain)/manifest.json"}]"#,
            "harbor.addonOrder": #"["\#(at)/manifest.json"]"#,
            "harbor.addon_origins.v1": #"{"\#(at)":"stremio"}"#,
            "harbor.somewhere.else": #"{"poster":"\#(at)/p.jpg","home":"\#(plain)/x"}"#,
        ]
        #expect(BackupFile.parts(entries) == [.settings, .addons, .webhooks, .other])
        let usual = try BackupFile.make(entries, wanted: BackupSection.usual, passphrase: nil, app: "x")
        #expect(!usual.text.contains("hidden") && usual.sealed == nil && usual.data.keys.sorted() == ["harbor.settings", "harbor.somewhere.else"])
        #expect(usual.data["harbor.settings"] == #"{"subFontSize":41}"#)
        #expect(usual.data["harbor.somewhere.else"] == #"{"poster":"/p.jpg","home":"\#(plain)/x"}"#)
        for wanted in [[BackupSection.settings, .webhooks], [.addons]] {
            #expect(throws: BackupFile.PassphraseNeeded.self) { try BackupFile.make(entries, wanted: wanted, passphrase: nil, app: "x") }
        }
        let all = try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: pass, app: "x")
        #expect(!all.text.contains("hidden"))
        #expect(try all.opened(pass).data == entries)
        // One without the other.
        let some = try BackupFile.make(entries, wanted: [.settings, .addons], passphrase: pass, app: "x")
        #expect(!some.text.contains("hidden"))
        #expect(try some.opened(pass).data["harbor.settings"] == #"{"subFontSize":41}"#)
        // Restored without them, the profile's own webhooks aren't touched.
        #expect(BackupShare.of(usual, active: ada, profiles: [ada])[0].sealed["webhooks"] == nil)
    }

    /// Webhooks without an address have nothing to hide.
    @Test func alertsOnTheMacStayInTheSettings() {
        let settings = #"{"webhooks":{"discordUrl":"","telegramUrl":" ","desktopEnabled":true}}"#
        #expect(BackupFile.withoutWebhooks(settings) == settings)
    }

    private func normal(_ s: String) throws -> JSON { (try? JSON(parsing: s)) ?? .string(s) }

    @Test func noSecretIsEverWrittenInTheOpen() async throws {
        var entries = try await entries()
        entries["harbor.vault-key.v2.acct"] = "secret-vault"
        entries["harbor.profile-keys.v1.default"] = #"{"tmdbKey":"secret-own"}"#
        entries["harbor.iptv.playlists.v1.p_aaaa1111_bbbb11"] = Self.playlists
        let secrets = ["tmdb-native", "trakt-native", "password-native", "secret-vault", "secret-own", "never"]
        #expect(BackupFile.parts(entries) == [.settings, .addons, .sessions, .apiKeys, .watchlist, .watchProgress, .searchHistory, .playerLayouts, .iptv, .iptvCredentials, .miscState, .other])
        #expect(throws: BackupFile.PassphraseNeeded.self) { try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: nil, app: "x") }
        let made = try BackupFile.make(entries, wanted: BackupSection.allCases, passphrase: pass, app: "x")
        for s in secrets { #expect(!made.text.contains(s), "\(s)") }
        // Without the parts that hold them, nothing asks for a passphrase and nothing of them is in it.
        let usual = try BackupFile.make(try await self.entries(), wanted: BackupSection.usual, passphrase: nil, app: "x")
        #expect(usual.sealed == nil)
        for s in secrets { #expect(!usual.text.contains(s), "\(s)") }
        #expect(usual.data.values.contains { $0.contains("open.m3u") })
    }
}
