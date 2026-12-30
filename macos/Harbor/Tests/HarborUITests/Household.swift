import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
import AppKit
@testable import HarborUI
#endif

/// Each of their tests has whole Harbors at work on the main thread: one after another, so what is timed elsewhere keeps its time.
@Suite(.serialized) enum Households {}

/// One Harbor account with several people, their Stremio logins and an addon, all on 127.0.0.1. For the Mac's tests and the phone's.
@MainActor
final class Household {
    struct Cloud {
        var docs: [String: (rev: Int, value: JSON)] = [:], states = 0
        /// How often a library was asked for whole or in part, and how often only what is in it and since when.
        var gets = 0, libraries = 0
        /// Films left at so many ms, by the key of the login they are in.
        var logins: [String: [String: Int]] = [:]
        var films: [String: Int] { get { logins["k"] ?? [:] } set { logins["k"] = newValue } }
        /// The keys something was written with.
        var puts: [String] = []
        var held = false, down = false
        /// Requests with this in their path or body wait, and how many do.
        var holds: String?, waiting = 0
        /// Requests with this in their path fail, and what the addon's row has.
        var fails: String?, row = ["tt9"]
        /// Films seen to their end, at the time they stand there with.
        var over: Set<String> = []
        /// Titles taken out of the library they were in.
        var gone: Set<String> = []
        /// What every show has out, as an addon says it.
        var videos: [JSON] = []
        /// An answer of a test's own.
        var also: @Sendable (Loopback.Request) -> Loopback.Response? = { _ in nil }
    }

    /// In the apps the model is there as long as they run, and what goes on by itself counts on it.
    private static var kept: [AppModel] = []

    nonisolated let cloud = Locked(Cloud())
    let key = Data(repeating: 7, count: 32).base64EncodedString()
    let me = Profile(syncId: "m_\(UUID().uuidString)", name: "Sam", color: "#888888", isPrimary: true, kid: false)
    let other = Profile(syncId: "o_\(UUID().uuidString)", name: "Lea", color: "#888888", isPrimary: false, kid: false)
    let child = Profile(syncId: "c_\(UUID().uuidString)", name: "Mia", color: "#888888", isPrimary: false, kid: true)
    /// Uses the owner's Stremio login, and has a history of its own.
    let guest: Profile
    var all: [Profile] { [me, other, child, guest] }

    init() {
        guest = Profile(syncId: "g_\(UUID().uuidString)", name: "Tom", color: "#888888", isPrimary: false, shareWith: me.syncId, kid: false)
        #if os(macOS)
        _ = NSApplication.shared
        #endif
        Self.ownFolder()
    }

    /// Before a test makes an app: on a Mac its files would lie among those of the installed one.
    static func ownFolder() {
        #if os(macOS)
        if AppPaths.testFolder == nil { AppPaths.testFolder = FileManager.default.temporaryDirectory.appending(path: "harbor-tests-\(UUID().uuidString)", directoryHint: .isDirectory) }
        #endif
    }

    func serve() async throws -> Loopback {
        let cloud = cloud, roster = try JSON(parsing: encodeRoster(all))
        cloud.withLock { $0.docs["account:profiles"] = (1, roster) }
        let answer: @Sendable (Loopback.Request) -> Loopback.Response = { r in
            if cloud.withLock({ $0.down }) { return .text("{}", status: 503) }
            if let own = cloud.withLock({ $0.also })(r) { return own }
            let body = (try? JSON(parsing: r.body))?.object ?? [:], login = body["authKey"]?.string ?? ""
            if let part = cloud.withLock({ $0.fails }), r.path.contains(part) { return .text("{}", status: 503) }
            func at(_ ms: Int) -> Int { 1_700_000_000_000 + ms }
            func film(_ id: String, _ ms: Int) -> JSON {
                let t = JSON.string(isoOf(at(ms))), (over, gone) = cloud.withLock { ($0.over.contains(id), $0.gone.contains(id)) }
                return ["_id": .string(id), "name": .string(id), "type": .string(id.hasPrefix("tt7") ? "series" : "movie"), "removed": .bool(gone), "temp": .bool(gone), "_ctime": t, "_mtime": t,
                        "state": ["lastWatched": t, "timeOffset": JSON(over ? 0 : ms), "duration": 6_000_000, "timesWatched": JSON(over ? 1 : 0), "flaggedWatched": JSON(over ? 1 : 0), "video_id": .string(id)]]
            }
            if r.path.hasSuffix("/sync/v1/state") {
                let docs = cloud.withLock { c in c.states += 1; return c.docs }
                while cloud.withLock({ $0.held }) { usleep(5_000) }
                return .text(JSON.object(["rev": 1, "docs": .array(docs.map { ["key": .string($0.key), "rev": JSON($0.value.rev), "value": $0.value.value] })]).serialized)
            }
            if r.path.hasSuffix("/sync/v1/push") {
                let results = (body["writes"]?.array ?? []).map { w in
                    cloud.withLock { c -> JSON in
                        let key = w["key"]!.string!, had = c.docs[key]
                        if (had?.rev ?? 0) != w["baseRev"]?.looseInt ?? 0 { return ["key": .string(key), "ok": false, "current": ["key": .string(key), "rev": JSON(had?.rev ?? 0), "value": had?.value ?? .null]] }
                        c.docs[key] = ((had?.rev ?? 0) + 1, w["value"] ?? .null)
                        return ["key": .string(key), "ok": true, "rev": JSON((had?.rev ?? 0) + 1)]
                    }
                }
                return .text(JSON.object(["results": .array(results)]).serialized)
            }
            if r.path.hasSuffix("/datastoreMeta") { return cloud.withLock { c in c.libraries += 1; return .text(JSON.object(["result": .array((c.logins[login] ?? [:]).map { [.string($0.key), JSON(at($0.value))] })]).serialized) } }
            if r.path.hasSuffix("/datastoreGet") {
                let ids = body["all"] == true ? nil : body["ids"]?.array?.compactMap(\.string)
                let films = cloud.withLock { c in c.gets += 1; return c.logins[login] ?? [:] }
                return .text(JSON.object(["result": .array(films.filter { ids?.contains($0.key) != false }.map { film($0.key, $0.value) })]).serialized)
            }
            if r.path.hasSuffix("/datastorePut") {
                cloud.withLock { c in
                    c.puts.append(login)
                    for x in body["changes"]?.array ?? [] { if let id = x["_id"]?.string {
                        // One that was never in it, only watched, counts as in it here.
                        if x["removed"] != true { c.gone.remove(id) } else if c.logins[login]?[id] != nil { c.gone.insert(id) }
                        c.logins[login, default: [:]][id] = x["state"]?["timeOffset"]?.looseInt ?? 0
                    } }
                }
                return .text(#"{"result":{"success":true}}"#)
            }
            // The household's one addon, here too: nothing is asked of a real one.
            let manifest: JSON = ["id": "here", "name": "Here", "version": "1.0.0", "types": ["movie", "series"], "resources": ["catalog", "meta"], "catalogs": [["type": "movie", "id": "top", "name": "Top"], ["type": "movie", "id": "new", "name": "New"]]]
            if r.path == "/manifest.json" { return .text(manifest.serialized) }
            if r.path.hasSuffix("/addonCollectionGet") {
                return .text(JSON.object(["result": ["addons": [["transportUrl": .string("http://\(r.headers["host"] ?? "")/manifest.json"), "manifest": manifest]]]]).serialized)
            }
            if let m = r.path.wholeMatch(of: /\/meta\/(movie|series)\/(.+)\.json/) {
                return .text(JSON.object(["meta": ["id": .string(String(m.2)), "type": .string(String(m.1)), "name": .string(String(m.2)), "poster": "", "videos": .array(cloud.withLock { $0.videos })]]).serialized)
            }
            if r.path.contains("/catalog/movie/") {
                let ids = r.path.contains("/top") ? cloud.withLock { $0.row } : ["tt8"]
                return .text(JSON.object(["metas": .array(ids.map { ["id": .string($0), "type": "movie", "name": "x", "background": "x"] })]).serialized)
            }
            return .text("{}", status: 404)
        }
        // What is held was answered as things stood then.
        let web = try await Loopback { r in
            let out = answer(r)
            if let part = cloud.withLock({ $0.holds }), r.path.contains(part) || r.body.contains(part) {
                cloud.withLock { $0.waiting += 1 }
                while cloud.withLock({ $0.holds != nil }) { usleep(5_000) }
            }
            return out
        }
        let set = try await tv(web)
        for p in [me, other, child] { #expect(try await set.vault.recordAddons(p.syncId, before: [], after: [AddonEntry(url: web.origin + "/manifest.json", id: "here", name: "Here", order: 0)])) }
        return web
    }

    func signIn(_ store: Store, _ secrets: Store) {
        store.set("sam", for: "harborUser"); store.set("acct-1", for: "harborUserId"); store.set(encodeRoster(all), for: "roster")
        for (k, v) in ["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": key] { secrets.set(v, for: k) }
    }

    /// Harbor with `p` in it and Home through.
    func app(_ web: Loopback, on p: Profile, secrets: any Store = MemoryStore()) async throws -> AppModel {
        let app = try await enters(web, p, secrets: secrets)
        try await until { app.phase == .main && app.browse != nil && app.libraryIsOurs && !app.homeLoading }
        return app
    }

    /// Its Home is the addon's rows alone, the big picture too: the curated ones' anime comes from a public service.
    func enters(_ web: Loopback, _ p: Profile, secrets: any Store = MemoryStore()) async throws -> AppModel {
        let store = MemoryStore()
        signIn(store, secrets)
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en", "HARBOR_DEV_SETTINGS": #"{"homeMode":"classic","heroFeed":"classic"}"#], store: store, secrets: secrets)
        Self.kept.append(app)
        try await until { app.accountRead > 0 }
        app.enter(p)
        return app
    }

    struct TV { let account: HarborAccount, vault: Vault }
    func tv(_ web: Loopback) async throws -> TV {
        let store = MemoryStore(), secrets = MemoryStore()
        signIn(store, secrets)
        let account = HarborAccount(store: store, secrets: secrets, api: web.origin), vault = Vault(store: store, secrets: secrets, harbor: account)
        await vault.ingest(try await account.state())
        return TV(account: account, vault: vault)
    }

    func until(_ done: () -> Bool) async throws { while !done() { try await Task.sleep(for: .milliseconds(10)) } }

    func watch(_ id: String, _ ms: Int, _ p: Profile, _ tv: TV) async {
        let t = nowMs()
        #expect(await tv.vault.keep(p.syncId, VaultEdit.of(OwnProgress.make(id: id, type: "movie", name: id, poster: nil, videoId: id, offsetMs: ms, durationMs: 6_000_000, point: nil, now: t), now: t)))
        await tv.vault.sendAllWaiting()
    }
}
