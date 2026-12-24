import Foundation
@testable import HarborKit
import Testing

/// Against what the released app makes of the same (scripts/native-plugins.mjs).
struct PluginRulesTests {
    static let files = PluginFiles(folder: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Plugins"))!
    let golden: JSON
    init() throws { golden = try fixture("plugins") }

    @Test func linksBecomeTheManifestsAddress() throws {
        for u in golden["urls"]!.array! {
            let text = u["in"]!.string!
            if let code = u["error"]?.string {
                #expect(throws: PluginError(PluginError.Code(rawValue: code)!)) { try PluginRepo.address(text) }
                continue
            }
            let url = try PluginRepo.address(text)
            #expect(url == u["value"]!.string!)
            #expect(PluginRepo.candidates(url) == u["candidates"]!.array!.map { $0.string! })
            #expect(PluginRepo.title("Repository", url) == u["title"]!.string!)
        }
        #expect(PluginRepo.pluginId(golden["at"]!.string!, "a") == golden["id"]!.string!)
        #expect(PluginRepo.links(" a, b\nc,,a ") == ["a", "b", "c"])
    }

    @Test func otherAppsListsAreNamed() throws {
        func code(_ s: String) throws -> PluginError.Code? {
            do { _ = try PluginRepo.read(JSON(parsing: s), at: "https://a.example/index.min.json"); return nil } catch let e as PluginError { return e.code }
        }
        #expect(try code(#"[{"name":"A","pkg":"eu.kanade.a","apk":"a.apk","version":"1"}]"#) == .tachiyomi)
        #expect(try code(#"{"meta":{"name":"Repo","signingKeyFingerprint":"ab"}}"#) == .tachiyomi)
        #expect(try code(#"{"buildTime":"2024","sources":[{"id":"A","version":"1.0"}]}"#) == .paperback)
        #expect(try code(#"{"sources":[]}"#) == .notARepo)
        #expect(try code("[]") == .notARepo)
    }

    @Test func repositoriesReadTheSame() throws {
        let at = golden["at"]!.string!
        for (i, r) in golden["repos"]!.array!.enumerated() {
            guard let want = r["value"]?.object, want["format"]?.string != "android-extension" else {
                // The released Mac edition refuses Android's after reading them.
                let code = r["error"]?.string ?? "android-extensions"
                #expect(throws: PluginError(PluginError.Code(rawValue: code)!), "\(i)") { try PluginRepo.read(r["in"]!, at: at) }
                continue
            }
            let got = try PluginRepo.read(r["in"]!, at: at)
            #expect(got.name == want["name"]?.string && got.homepage == want["homepage"]?.string && got.script == (want["format"] == "provider-script"), "\(i)")
            let entries = want["entries"]!.array!
            #expect(got.entries.count == entries.count, "\(i)")
            for (g, e) in zip(got.entries, entries) {
                var made = try JSON(parsing: JSONEncoder().encode(g)).object!
                made["script"] = nil
                #expect(JSON.object(made) == .object(e.object!.removing(["format", "platforms"])), "\(i) \(g.id)")
            }
        }
    }

    @Test func answersBecomeTheSameStreams() throws {
        let read = PluginStreams(fence: Self.files.fence)
        for (i, a) in golden["answers"]!.array!.enumerated() {
            let r = a["req"]!
            let q = PluginRequest(movie: r["type"] == "movie", id: r["id"]!.string!, ids: ["tt1"], imdbId: nil, tmdb: nil, title: r["title"]!.string!, year: r["year"]?.int,
                                  season: r["season"]?.int, episode: r["episode"]?.int, absoluteEpisode: r["absoluteEpisode"]?.int)
            #expect(PluginStreams.fileName(q, quality: "720p", language: "en") == a["name"]!.string!)
            let got = read.read(a["raw"]!, for: q, plugin: "Plug"), want = a["streams"]!.array!.map { JSON.object($0.object!.removing(["addonId", "addonName", "addonUrl"])) }
            #expect(got.count == want.count, "\(i)")
            for (k, (g, w)) in zip(got, want).enumerated() { #expect(g == w, "\(i).\(k)\n\(g.serialized)\n\(w.serialized)") }
        }
    }

    @Test func aHostIsTheSameSiteOnlyWhereTheReleasedAppSaysSo() {
        for h in golden["hosts"]!.array!.map({ $0.array! }) { #expect(PluginFence.sameSite(h[0].string, h[1].string) == h[2].bool!, "\(h)") }
    }

    @Test func onlyThePublicWebIsAllowed() {
        for s in golden["safe"]!.array! { #expect(((try? Self.files.fence.allow(s["in"]!.string!)) != nil) == s["ok"]!.bool!, "\(s["in"]!.string!)") }
        // http_fetch.rs, `is_public_network_ip`.
        for no in ["0.1.2.3", "10.1.1.1", "100.64.0.1", "127.0.0.1", "169.254.169.254", "172.31.0.1", "192.0.0.8", "192.0.2.1", "192.88.99.1", "192.168.0.1", "198.18.0.1", "198.51.100.1", "203.0.113.9", "224.0.0.1", "255.255.255.255",
                   "::", "::1", "::ffff:10.0.0.1", "fe80::1", "fc00::1", "ff02::1", "2001:db8::1", "2002:a00:1::", "2001:0:1::", "64:ff9b::a00:1"] { #expect(NetAddress(no)?.isPublic == false, "\(no)") }
        for yes in ["1.1.1.1", "100.128.0.1", "172.32.0.1", "8.8.8.8", "192.1.0.1", "::ffff:8.8.8.8", "2606:4700::1111", "2a00:1450:4001::1"] { #expect(NetAddress(yes)?.isPublic == true, "\(yes)") }
    }

    @Test func headersWhileOnlyLookedAt() {
        let h = ["Cookie": "a", "Authorization": "b", "Referer": "https://a.example/", "sec-fetch-mode": "c", "X-Mine": "d", "Host": "e", "X-Harbor-Any": "f", "Accept-Encoding": "br", "Content-Length": "9"]
        #expect(PluginFence.sent(h, open: false) == ["X-Mine": "d"])
        #expect(Set(PluginFence.sent(h, open: true).keys) == ["Cookie", "Authorization", "Referer", "sec-fetch-mode", "X-Mine"])
        #expect(PluginFence.shown(["set-cookie": "a", "content-type": "b", "x-other": "c"]) == ["content-type": "b"])
    }

    @Test func whatTheIdsSay() {
        #expect(PluginRequest.tmdb(["tt1", "tmdb:movie:5"], tv: true) == .init(id: 5, tv: false))
        #expect(PluginRequest.tmdb(["tmdb:7:1:2"], tv: true) == .init(id: 7, tv: true))
        #expect(PluginRequest.imdb(["kitsu:1", "tt12:1:2"]) == "tt12")
        #expect(PluginRequest.episode("tt12:1:2")! == (1, 2))
        #expect(PluginRequest.episode("kitsu:1:2") == nil)
    }

    @Test func theShelfKeepsAndChecks() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "plugins-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = PluginShelf(folder: folder)
        var repo = try PluginRepo.read(["plugins": [["id": "a", "name": "A", "entry": "a.js"]]], at: "https://e.example/manifest.json")
        repo.checkedAt = Date(timeIntervalSince1970: 1)
        let one = try shelf.keep("one"), two = try shelf.keep("two")
        let first = InstalledPlugin(repo: repo, entry: repo.entries[0], hash: one, before: nil)
        var p = InstalledPlugin(repo: repo, entry: repo.entries[0], hash: two, before: first)
        p.values = JSON.Object([("k", true), ("t", "x")])
        try shelf.write([repo], [p])
        let read = shelf.read()
        #expect(read.repos == [repo] && read.plugins == [p])
        #expect(shelf.source(one) == "one" && shelf.source(two) == "two")
        p.previous = nil
        try shelf.write([repo], [p])
        #expect(shelf.source(one) == nil)
        try "changed".write(to: folder.appending(path: "\(two).js"), atomically: true, encoding: .utf8)
        #expect(shelf.source(two) == nil)
        #expect(shelf.read().plugins[0].filesChanged && !shelf.read().plugins[0].runs(adult: true))
        #expect(shelf.source("../x") == nil)
    }
}
