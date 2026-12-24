import Foundation
import Testing
@testable import HarborKit

struct RemoteServerTests {
    private let hash = String(repeating: "ab", count: 20)
    private func settings(_ url: String, strict: Bool = false) -> JSON.Object { ["remoteStreamServerUrl": .string(url), "remoteStreamServerStrict": .bool(strict)] }

    @Test func anAddressGetsAScheme() {
        #expect(RemoteServer.address(" 192.168.1.50:11470/ ") == "http://192.168.1.50:11470")
        #expect(RemoteServer.address("HTTPS://home.example//") == "HTTPS://home.example")
        #expect(RemoteServer.address("  ") == "")
        #expect(RemoteServer(settings: settings("")) == nil)
        #expect(RemoteServer(settings: settings("box:1", strict: true))?.strict == true)
    }

    @Test func aProbeTellsAnswersApart() async {
        #expect(await RemoteServer.probe("http://a", http: StubHTTP { r in HTTPResponse(r.url == "http://a/settings" ? 200 : 500, "{}") }).ok)
        #expect(await RemoteServer.probe("http://a", http: StubHTTP { _ in HTTPResponse(404, "") }) == .refused(404))
        #expect(await RemoteServer.probe("http://a", http: StubHTTP { _ in throw Unreachable() }) == .silent)
    }

    private func server(files: String) -> StubHTTP {
        StubHTTP { r in r.url.hasSuffix("/create") ? HTTPResponse(200, files) : HTTPResponse(200, "{}") }
    }

    @Test func theEpisodeIsPickedFromItsFiles() async throws {
        let s = try #require(RemoteServer(settings: settings("http://box:11470")))
        let t = TorrentSource(infoHash: hash, trackers: ["udp://t.example:80"])
        let http = server(files: #"{"files":[{"name":"Show.S01E01.mkv","length":9},{"path":"Show/Show.S01E02.mkv","length":8}]}"#)
        let link = try await s.open(t, episode: EpisodeHint(season: 1, episode: 2), name: "a b.mkv", http: http)
        #expect(link == "http://box:11470/\(hash)/1?tr=udp%3A%2F%2Ft.example%3A80&f=a%20b.mkv")
        await #expect(throws: RemoteServer.Trouble.wrongEpisode) { try await s.open(t, episode: EpisodeHint(season: 3, episode: 9), name: nil, http: http) }
        await #expect(throws: RemoteServer.Trouble.noFiles) { try await s.open(t, episode: nil, name: nil, http: server(files: "{}")) }
        await #expect(throws: RemoteServer.Trouble.unreachable) { try await s.open(t, episode: nil, name: nil, http: StubHTTP { _ in throw Unreachable() }) }
    }

    @Test func whatIsSaidWhenItFails() throws {
        #expect(try #require(RemoteServer(settings: settings("a", strict: true))).code(.unreachable) == "remote-server-unreachable-strict")
        #expect(try #require(RemoteServer(settings: settings("a"))).code(.unreachable) == "remote-server-unreachable")
    }

    @Test func aServerElsewhereStandsInForThisMac() {
        func rules(_ more: JSON.Object) -> TorrentRules {
            var s: JSON.Object = ["torrentsDisabled": false, "directTorrentStream": false]
            for (k, v) in more { s[k] = v }
            return TorrentRules(settings: s)
        }
        #expect(!rules([:]).enabled)
        let away = rules(settings("http://box"))
        #expect(away.enabled && !away.local)
        let strict = rules(["directTorrentStream": true, "remoteStreamServerUrl": "http://box", "remoteStreamServerStrict": true])
        #expect(strict.enabled && !strict.local)
        #expect(rules(["directTorrentStream": true, "remoteStreamServerUrl": "http://box"]).local)
        // Off is off, whatever stands elsewhere.
        #expect(!rules(["torrentsDisabled": true, "remoteStreamServerUrl": "http://box"]).enabled)
    }
}

struct FirstGuessTests {
    private func guess(_ l: String..., region: String?) -> FirstGuess { FirstGuess(preferred: l, region: region, regions: ["US", "DE", "IN"]) }

    @Test func theMacsOwnLanguageAndRegion() {
        #expect(guess("de-AT", "en", region: "DE") == guess("de", region: "de"))
        #expect(guess("de-AT", region: "DE").language == "de")
        #expect(guess("zh-Hans-CN", region: "CN").language == "zh")
        #expect(guess("zh-Hans-CN", region: "CN").region == nil)
    }

    @Test func englishStaysWhereverItIsSpoken() {
        let india = guess("en-IN", "hi-IN", region: "IN")
        #expect(india.language == nil && india.region == "IN")
        #expect(guess("en-US", region: "US").isEmpty)
        #expect(guess("sv-SE", region: nil).isEmpty)
    }
}

struct SettingsListsTests {
    @Test func everyBlockedHostIsARule() throws {
        let rules = try #require(try JSON.parse(AdHosts.rules).array)
        #expect(rules.count >= 60)
        for r in rules {
            #expect(r.object?.object("action")?.string("type") == "block")
            let filter = try #require(r.object?.object("trigger")?.string("url-filter"))
            #expect((try? NSRegularExpression(pattern: filter)) != nil)
        }
    }

    @Test func flags() {
        #expect(Flags.region("de") == "🇩🇪")
        #expect(Flags.region("") == nil)
        #expect(Flags.language("Japanese") == "🇯🇵")
    }
}
