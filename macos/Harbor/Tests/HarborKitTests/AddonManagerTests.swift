import Testing
@testable import HarborKit

struct AddonManagerTests {
    private func addon(_ id: String, url: String? = nil, isProtected: Bool = false, extra: String? = nil) -> JSON.Object {
        var o: JSON.Object = [
            "transportUrl": .string(url ?? "https://\(id).example/manifest.json"),
            "transportName": .string(""),
            "manifest": .object(["id": .string(id), "name": .string(id.uppercased()), "version": .string("1.0.0")]),
            "flags": .object(["official": .bool(false), "protected": .bool(isProtected)]),
        ]
        if let extra { o = o.setting([("extra", .string(extra))]) }
        return o
    }

    private func ids(_ list: [JSON.Object]?) -> [String?]? { list?.map { AddonManager.idOf($0) } }
    private func url(_ a: JSON.Object) -> String { AddonManager.urlOf(a)! }

    @Test func moveKeepsOthers() {
        let list = [addon("a"), addon("b"), addon("c"), addon("d")]
        #expect(ids(AddonManager.move(list, url: url(list[2]), by: -1)) == ["a", "c", "b", "d"])
        #expect(ids(AddonManager.move(list, url: url(list[2]), by: 1)) == ["a", "b", "d", "c"])
        // At either end, or for an address not installed, nothing moves.
        #expect(ids(AddonManager.move(list, url: url(list[0]), by: -1)) == ["a", "b", "c", "d"])
        #expect(ids(AddonManager.move(list, url: url(list[3]), by: 1)) == ["a", "b", "c", "d"])
        #expect(ids(AddonManager.move(list, url: "https://gone.example/manifest.json", by: 1)) == ["a", "b", "c", "d"])
        // The descriptors themselves are untouched.
        #expect(AddonManager.move(list, url: url(list[2]), by: -1)[2] == list[1])
    }

    @Test func removeRefusesProtected() {
        let cinemeta = addon(AddonManager.cinemetaId, url: "https://v3-cinemeta.strem.io/manifest.json")
        let local = addon("org.stremio.local", url: "http://127.0.0.1:11470/local-addon/manifest.json", isProtected: true)
        let list = [cinemeta, addon("a"), local, addon("b")]
        // Cinemeta even when Stremio doesn't flag it, and whatever Stremio flags protected.
        #expect(AddonManager.remove(list, url: url(cinemeta)) == nil)
        #expect(AddonManager.remove(list, url: url(local)) == nil)
        #expect(AddonManager.remove(list, url: "https://gone.example/manifest.json") == nil)
        #expect(ids(AddonManager.remove(list, url: url(list[1]))) == [AddonManager.cinemetaId, "org.stremio.local", "b"])
        // A Harbor shelf keeps nothing back.
        #expect(AddonManager.remove(list, url: url(cinemeta), keepProtected: false)?.count == 3)
    }

    @Test func replaceInPlace() {
        let list = [addon("a", extra: "kept"), addon("b"), addon("c")]
        let configured = addon("b", url: "https://b.example/opts=xyz/manifest.json")
        let out = AddonManager.replace(list, url: url(list[1]), with: configured)
        #expect(ids(out) == ["a", "b", "c"])
        #expect(AddonManager.urlOf(out[1]) == "https://b.example/opts=xyz/manifest.json")
        // Fields this app doesn't know survive the write.
        #expect(out[0].text("extra") == "kept")
        // The new address already installed further down: one copy, in the old one's place.
        let twice = [addon("a"), addon("b"), addon("c"), configured]
        #expect(
            AddonManager.replace(twice, url: url(twice[1]), with: configured).map { AddonManager.urlOf($0) }
                == ["https://a.example/manifest.json", "https://b.example/opts=xyz/manifest.json", "https://c.example/manifest.json"]
        )
        // An address not installed changes nothing.
        #expect(AddonManager.replace(list, url: "https://gone.example/manifest.json", with: configured) == list)
    }

    @Test func addsAtTheEndUnlessInstalled() {
        let list = [addon("a"), addon("b")]
        #expect(ids(AddonManager.add(list, addon("c"))) == ["a", "b", "c"])
        #expect(AddonManager.add(list, addon("b")) == nil)
    }

    @Test func normalisesStremioScheme() {
        #expect(AddonManager.normalise("stremio://torrentio.strem.fun/abc/manifest.json") == "https://torrentio.strem.fun/abc/manifest.json")
        #expect(AddonManager.normalise("  https://torrentio.strem.fun/configure ") == "https://torrentio.strem.fun/manifest.json")
        #expect(AddonManager.normalise("https://addon.example/x/#/configure") == "https://addon.example/x/manifest.json")
        #expect(AddonManager.normalise("addon.example/") == "https://addon.example/manifest.json")
        #expect(AddonManager.normalise("https://addon.example/manifest.json?k=1") == "https://addon.example/manifest.json?k=1")
        #expect(AddonManager.normalise("not an address") == nil)
        #expect(AddonManager.normalise("") == nil)
        #expect(AddonManager.normalise("ftp://addon.example/manifest.json") == nil)
        // And back: where an addon's options are set. Only the addon's own page: the configured
        // path can hold a debrid key, and this address goes to the phone through Harbor's service.
        #expect(
            AddonManager.configurePage("https://torrentio.strem.fun/providers=yts,eztv|sort=qualitysize|realdebrid=ABCDEF0123456789/manifest.json")
                == "https://torrentio.strem.fun/configure"
        )
        #expect(AddonManager.configurePage("https://torrentio.strem.fun/manifest.json?k=1") == "https://torrentio.strem.fun/configure")
        #expect(AddonManager.configurePage("http://user:secret@127.0.0.1:7000/abc/manifest.json") == "http://127.0.0.1:7000/configure")
    }

    @Test func normaliseKeepsKotlinsRules() {
        // The scheme and the page names match in any case; the rest of the address is kept as typed.
        #expect(AddonManager.normalise("STREMIO://Addon.Example/Configure/") == "https://Addon.Example/manifest.json")
        #expect(AddonManager.normalise("HTTP://addon.example/x/MANIFEST.JSON") == "HTTP://addon.example/x/MANIFEST.JSON")
        #expect(AddonManager.normalise("https://addon.example/#/configure/") == "https://addon.example/manifest.json")
        #expect(AddonManager.normalise("https://addon.example/a/configure/configure") == "https://addon.example/a/configure/manifest.json")
        #expect(AddonManager.normalise("https://addon.example///") == "https://addon.example/manifest.json")
        // A host with no dot is refused, unless it is this machine.
        #expect(AddonManager.normalise("https://addon/manifest.json") == nil)
        #expect(AddonManager.normalise("localhost:7000") == "https://localhost:7000/manifest.json")
        #expect(AddonManager.normalise("http://127.0.0.1:7000/configure") == "http://127.0.0.1:7000/manifest.json")
        // Any space in it, however it is spelt, and the address is refused.
        #expect(AddonManager.normalise("https://addon.example/a b") == nil)
        #expect(AddonManager.normalise("https://addon.example/a\u{A0}b") == nil)
        #expect(AddonManager.normalise("https://addon.example/a\u{1F}b") == nil)
        // Not a web address.
        #expect(AddonManager.normalise("mailto://addon.example") == nil)
        #expect(AddonManager.normalise("   ") == nil)
    }

    @Test func readsWhatAnAddonSaysOfItself() {
        var a = addon("x")
        #expect(!AddonManager.configurable(a))
        #expect(!AddonManager.needsSetup(a))
        func withHints(_ hints: JSON) -> JSON.Object {
            var m = a.object("manifest")!
            m = m.setting([("behaviorHints", hints)])
            return a.setting([("manifest", .object(m))])
        }
        a = withHints(.object(["configurable": .bool(true)]))
        #expect(AddonManager.configurable(a) && !AddonManager.needsSetup(a))
        a = withHints(.object(["configurationRequired": .string("true")]))
        #expect(AddonManager.configurable(a) && AddonManager.needsSetup(a))
        // Only a real yes counts.
        a = withHints(.object(["configurable": .string("yes"), "configurationRequired": .number("1")]))
        #expect(!AddonManager.configurable(a))
        // A blank name is no name.
        #expect(AddonManager.nameOf(["manifest": .object(["name": .string("  ")])]) == "Addon")
        #expect(AddonManager.nameOf([:]) == "Addon")
        #expect(AddonManager.nameOf(addon("x")) == "X")
        #expect(AddonManager.idOf([:]) == nil)
        #expect(AddonManager.urlOf(["transportUrl": .null]) == nil)
    }

    @Test func saysWhatItGives() {
        func manifest(_ resources: [JSON], catalogs: [JSON] = []) -> JSON.Object {
            ["manifest": .object(["resources": .array(resources), "catalogs": .array(catalogs)])]
        }
        #expect(AddonManager.gives(manifest([.string("stream")])) == "Sources")
        #expect(AddonManager.gives(manifest([.string("catalog"), .object(["name": .string("stream"), "types": .array([])]), .string("subtitles")])) == "Titles · Sources · Subtitles")
        #expect(AddonManager.gives(manifest([.string("meta")], catalogs: [.object([:])])) == "Titles")
        #expect(AddonManager.gives(manifest([.string("meta"), .null, .array([])])) == "")
        #expect(AddonManager.gives([:]) == "")
    }

    @Test func describesAManifestAsStremioInstallsIt() throws {
        let manifest: JSON.Object = ["id": .string("a.b"), "name": .string("A"), "version": .string("1")]
        let d = try #require(AddonManager.descriptor(url: "https://a.example/manifest.json", manifest: manifest))
        #expect(d.keys == ["transportUrl", "transportName", "manifest", "flags"])
        #expect(d.text("transportName") == "http")
        #expect(d.object("manifest") == manifest)
        #expect(d.object("flags") == ["official": .bool(false), "protected": .bool(false)])
        #expect(AddonManager.descriptor(url: "u", manifest: ["id": .string("a"), "name": .string(" ")]) == nil)
        #expect(AddonManager.descriptor(url: "u", manifest: ["id": .string(""), "name": .string("A")]) == nil)
        #expect(AddonManager.descriptor(url: "u", manifest: ["name": .string("A")]) == nil)
    }
}
