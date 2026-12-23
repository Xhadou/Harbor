import Foundation
import Synchronization
import Testing
@testable import HarborKit

// SigninsTest.kt (less adoptsEarlierConnections: no earlier Mac build kept them otherwise) and ScrobbleTest.kt.
struct SigninsTests {
    let trakt = TrackerSession(access: "acc", refresh: "ref", expiresAt: 2_000_000_000_000, username: "me")
    var v: String { MacSession.encode(.trakt, trakt, malApp: "") }

    func trackers(changed: @escaping @Sendable (String) -> Void = { _ in }) -> Trackers {
        Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, changed: changed)
    }

    @Test func macShapes() {
        let now = 1_900_000_000_000
        #expect(MacSession.decode(.trakt, MacSession.encode(.trakt, trakt, nowMs: now, malApp: ""), malApp: "") == trakt)
        let simkl = TrackerSession(access: "acc", refresh: "ref", expiresAt: 2_000_000_000_000, username: "me")
        #expect(MacSession.decode(.simkl, MacSession.encode(.simkl, simkl, nowMs: now, malApp: ""), malApp: "") == simkl)
        // Tokens from before this fork had its own Simkl app.
        #expect(MacSession.decode(.simkl, #"{"accessToken":"s","username":null}"#, malApp: "") == nil)
        #expect(MacSession.decode(.trakt, #"{"username":"x"}"#, malApp: "") == nil)
        // Tokens from before this fork had its own Trakt app.
        #expect(MacSession.decode(.trakt, #"{"accessToken":"a","refreshToken":"r","createdAt":1,"expiresIn":2}"#, malApp: "") == nil)
        #expect(MacSession.decode(.trakt, "not json", malApp: "") == nil)
    }

    @Test func theStoredShapesAreTheMacs() throws {
        let json = try JSON(parsing: MacSession.encode(.trakt, trakt, nowMs: 1_900_000_000_000, malApp: ""))
        #expect(json == ["app": .string(traktClientId), "accessToken": "acc", "refreshToken": "ref", "createdAt": 1_900_000_000, "expiresIn": 100_000_000, "username": "me"])
        let anilist = TrackerSession(access: "a", expiresAt: 9, username: "me", userId: 42)
        let back = MacSession.decode(.aniList, MacSession.encode(.aniList, anilist, nowMs: 1, malApp: ""), malApp: "")
        #expect(back == anilist)
    }

    @Test func aMalConnectionMustBelongToThisBuildsApp() {
        let mal = TrackerSession(access: "acc", refresh: "ref", expiresAt: 9_000, username: "me")
        let ours = MacSession.encode(.mal, mal, nowMs: 0, malApp: "ours")
        #expect(MacSession.decode(.mal, ours, malApp: "ours") == mal)
        // Another MyAnimeList app's tokens can't be renewed with ours.
        #expect(MacSession.decode(.mal, ours, malApp: "theirs") == nil)
        #expect(MacSession.decode(.mal, #"{"accessToken":"a","refreshToken":"r","createdAt":1,"expiresAt":9,"userName":"me"}"#, malApp: "ours") == nil)
        // A build given no client id uses no connection at all.
        #expect(MacSession.decode(.mal, MacSession.encode(.mal, mal, nowMs: 0, malApp: ""), malApp: "") == nil)
    }

    @Test func newestWins() async {
        let tr = trackers()
        // Nothing here: the vault's connection is taken, nothing to send back.
        #expect(await !tr.merge("me", incoming: [Tracker.trakt.key: SigninEntry(t: 100, v: v)], incomingChoices: [:]))
        #expect(await tr.session("me", .trakt)?.access == "acc")
        // An older disconnect doesn't undo it; a newer one does.
        _ = await tr.merge("me", incoming: [Tracker.trakt.key: SigninEntry(t: 50, v: nil)], incomingChoices: [:])
        #expect(await tr.session("me", .trakt)?.access == "acc")
        _ = await tr.merge("me", incoming: [Tracker.trakt.key: SigninEntry(t: 200, v: nil)], incomingChoices: [:])
        #expect(await tr.session("me", .trakt) == nil)
        // Keys this app doesn't use are left alone.
        _ = await tr.merge("me", incoming: ["harbor.other.session.v1": SigninEntry(t: 300, v: "x")], incomingChoices: [:])
        #expect(await tr.entries("me")["harbor.other.session.v1"] == nil)
    }

    @Test func eachProfileUsesItsOwnOrThePrimarys() async {
        let tr = trackers()
        _ = await tr.merge("me", incoming: [Tracker.trakt.key: SigninEntry(t: 100, v: v)], incomingChoices: [:])
        // No choice yet: the primary's, as for profiles from before choices.
        #expect(await tr.session("kid", .trakt)?.access == "acc")
        _ = await tr.merge("kid", incoming: [:], incomingChoices: [Tracker.trakt.key: SigninEntry(t: 5, v: "own")])
        #expect(await tr.session("kid", .trakt) == nil)
        // An older choice doesn't undo a newer one.
        _ = await tr.merge("kid", incoming: [:], incomingChoices: [Tracker.trakt.key: SigninEntry(t: 4, v: "primary")])
        #expect(await tr.source("kid", Tracker.trakt.key) == "own")
        // The primary always uses its own; choices also cover the keys typed on the Mac.
        #expect(await tr.source("me", Tracker.trakt.key) == "own")
        _ = await tr.merge("kid", incoming: [:], incomingChoices: ["tmdbKey": SigninEntry(t: 6, v: "own")])
        #expect(await tr.source("kid", "tmdbKey") == "own")
    }

    @Test func aBorrowedConnectionIsntTheProfilesToEnd() async {
        let tr = trackers()
        _ = await tr.merge("me", incoming: [Tracker.trakt.key: SigninEntry(t: 100, v: v)], incomingChoices: [:])
        await tr.disconnect("kid", .trakt)
        #expect(await tr.session("me", .trakt)?.access == "acc")
    }

    @Test func localChangesAreSentForTheirProfile() async {
        let told = Locked<[String]>([])
        let tr = trackers { p in told.withLock { $0.append(p) } }
        let simkl = #"{"accessToken":"s","username":"me"}"#
        _ = await tr.merge("kid", incoming: [Tracker.simkl.key: SigninEntry(t: 100, v: simkl)], incomingChoices: [Tracker.simkl.key: SigninEntry(t: 100, v: "own")])
        #expect(told.withLock { $0 }.isEmpty)
        await tr.disconnect("kid", .simkl)
        #expect(told.withLock { $0 } == ["kid"])
        // The vault still has the connection: this Mac's later disconnect is to be sent.
        #expect(await tr.merge("kid", incoming: [Tracker.simkl.key: SigninEntry(t: 100, v: simkl)], incomingChoices: [:]))
        #expect(await tr.session("kid", .simkl) == nil)
        await tr.setSource("kid", Tracker.simkl.key, "primary")
        #expect(told.withLock { $0 } == ["kid", "kid"])
    }

    @Test func theSigninsAreSecretsAndTheChoicesAreNot() async {
        let store = MemoryStore(), secrets = MemoryStore()
        let tr = Trackers(store: store, secrets: secrets, version: "test", primary: { "me" })
        _ = await tr.merge("kid", incoming: [Tracker.trakt.key: SigninEntry(t: 1, v: v)], incomingChoices: [Tracker.trakt.key: SigninEntry(t: 1, v: "own")])
        #expect(secrets.keys == ["signins.v2"])
        #expect(store.keys == ["signinSources"])
        #expect(store.string("signinSources")?.contains("acc") == false)
    }

    // MARK: Simkl's sign-in

    static let day = 24 * 3_600_000

    struct Sent: Sendable {
        let path: String
        let token: String?
        let form: String
    }

    final class Simkl: Sendable {
        let sent = Locked<[Sent]>([])
        let told = Locked<[String]>([])
        let trackers: Trackers

        init(_ answer: @escaping @Sendable (Sent) -> (Int, String)) {
            let sent = self.sent, told = self.told
            let http = StubHTTP { r in
                let s = Sent(path: URL(string: r.url)!.path, token: r.headers["Authorization"]?.removePrefix("Bearer "), form: r.bodyText)
                sent.withLock { $0.append(s) }
                let (status, body) = answer(s)
                return HTTPResponse(status: status, body: Data(body.utf8))
            }
            trackers = Trackers(
                store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http,
                changed: { p in told.withLock { $0.append(p) } }, sleep: { _ in })
        }

        var paths: [String] { sent.withLock { $0.map(\.path) } }

        func connected(access: String = "access-1", expiresIn: Int = 7 * day) async -> TrackerSession {
            let s = TrackerSession(access: access, refresh: "refresh-1", expiresAt: nowMs() + expiresIn, username: "me")
            await trackers.save("me", .simkl, s)
            told.withLock { $0 = [] }
            return s
        }
    }

    static func tokens(_ access: String, scope: String = "media:read media:write") -> (Int, String) {
        (200, #"{"access_token":"\#(access)","refresh_token":"refresh-1","expires_in":604800,"token_type":"Bearer","scope":"\#(scope)"}"#)
    }

    @Test func simklConnectsWithACodeThatMayReadAndWrite() async throws {
        let asked = Locked(0)
        let simkl = Simkl { s in
            switch s.path {
            case "/oauth2/device": (200, #"{"device_code":"device","user_code":"ABCD-EFGH","verification_uri":"https://simkl.com/pin","expires_in":900,"interval":5}"#)
            case "/oauth2/token": asked.withLock { $0 += 1; return $0 } < 3 ? (400, #"{"error":"authorization_pending"}"#) : Self.tokens("access-1")
            default: (200, #"{"user":{"name":"me"}}"#)
            }
        }
        let tr = simkl.trackers
        let code = try await tr.deviceCode(.simkl)
        #expect(code.userCode == "ABCD-EFGH")
        #expect(code.url == "simkl.com/pin")
        let sent = simkl.sent.withLock { $0 }
        #expect(sent[0].form.contains("scope=media%3Aread%20media%3Awrite"), "\(sent[0].form)")
        #expect(await tr.await("me", code) == nil)
        let token = simkl.sent.withLock { $0[1] }
        #expect(token.form.contains("device_code=device") && token.form.contains("grant-type%3Adevice_code"), "\(token.form)")
        let s = try #require(await tr.session("me", .simkl))
        #expect([s.access, s.refresh, s.username] == ["access-1", "refresh-1", "me"])
        #expect(s.expiresAt > nowMs() + 6 * Self.day)
    }

    @Test func simklRefusesAReadOnlyGrant() async {
        let simkl = Simkl { _ in Self.tokens("access-1", scope: "media:read") }
        let why = await simkl.trackers.await("me", DeviceCode(tracker: .simkl, userCode: "ABCD-EFGH", url: "simkl.com/pin", deviceCode: "device", intervalSec: 1, expiresAt: nowMs() + 60_000))
        #expect(why != nil)
        #expect(await simkl.trackers.session("me", .simkl) == nil)
    }

    @Test func simklRenewsATokenInItsLastDayFirst() async throws {
        let simkl = Simkl { s in s.path == "/oauth2/token" ? Self.tokens("access-2") : (201, "{}") }
        let s = await simkl.connected(expiresIn: Self.day / 2)
        #expect(try await simkl.trackers.simklPost("me", s, "/scrobble/start", [:]) == 201)
        #expect(simkl.sent.withLock { $0.map { "\($0.path) \($0.token ?? "-")" } } == ["/oauth2/token -", "/scrobble/start access-2"])
        #expect(await simkl.trackers.session("me", .simkl)?.access == "access-2")
        #expect(await simkl.trackers.session("me", .simkl)?.username == "me")
        #expect(simkl.told.withLock { $0 } == ["me"])
    }

    @Test func simklRenewsOnceWhenRefused() async throws {
        let simkl = Simkl { s in s.path == "/oauth2/token" ? Self.tokens("access-2") : (s.token == "access-2" ? 201 : 401, "{}") }
        #expect(try await simkl.trackers.simklPost("me", await simkl.connected(), "/scrobble/stop", [:]) == 201)
        #expect(simkl.paths.filter { $0 == "/oauth2/token" }.count == 1)
    }

    @Test func simklUsesATokenTheMacAlreadyRenewed() async throws {
        let simkl = Simkl { s in (s.token == "from-the-mac" ? 201 : 401, "{}") }
        let old = await simkl.connected()
        _ = await simkl.connected(access: "from-the-mac")
        #expect(try await simkl.trackers.simklPost("me", old, "/scrobble/stop", [:]) == 201)
        #expect(!simkl.paths.contains("/oauth2/token"))
    }

    @Test func aSpentSimklGrantIsClearedHereOnly() async throws {
        let simkl = Simkl { s in s.path == "/oauth2/token" ? (400, #"{"error":"invalid_grant"}"#) : (401, "{}") }
        #expect(try await simkl.trackers.simklPost("me", await simkl.connected(), "/scrobble/stop", [:]) == 401)
        #expect(await simkl.trackers.session("me", .simkl) == nil)
        #expect(simkl.told.withLock { $0 }.isEmpty)
    }

    @Test func aSimklRenewalThatCouldNotBeMadeKeepsTheConnection() async throws {
        let simkl = Simkl { s in (s.path == "/oauth2/token" ? 502 : 401, "{}") }
        #expect(try await simkl.trackers.simklPost("me", await simkl.connected(), "/scrobble/stop", [:]) == 401)
        #expect(await simkl.trackers.session("me", .simkl)?.access == "access-1")
    }

    @Test func aTraktScrobbleCarriesTheIdsAndTheClientId() async throws {
        let sent = Locked<[HTTPRequest]>([])
        let http = StubHTTP { r in sent.withLock { $0.append(r) }; return HTTPResponse(status: 201, body: Data("{}".utf8)) }
        let tr = Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http)
        await tr.save("me", .trakt, TrackerSession(access: "acc", refresh: "ref", expiresAt: nowMs() + 7 * Self.day, username: "me"))
        let target = try #require(ScrobbleTarget.of(type: "series", id: "tt0903747", videoId: "tt0903747:2:5"))
        await tr.scrobble("kid", .trakt, action: "start", target: target, progress: 12.345)
        let r = try #require(sent.withLock { $0.first })
        #expect(r.url == "https://api.trakt.tv/scrobble/start")
        #expect(r.headers["trakt-api-key"] == traktClientId)
        #expect(r.headers["Authorization"] == "Bearer acc")
        #expect(try JSON(parsing: r.bodyText) == ["progress": 12.35, "show": ["ids": ["imdb": "tt0903747"]], "episode": ["season": 2, "number": 5]])
    }

    @Test func aTickGoesToBothHistories() async throws {
        let sent = Locked<[HTTPRequest]>([])
        let http = StubHTTP { r in sent.withLock { $0.append(r) }; return HTTPResponse(status: 201, body: Data("{}".utf8)) }
        let tr = Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http)
        for t in [Tracker.trakt, .simkl] { await tr.save("me", t, TrackerSession(access: "acc", refresh: "ref", expiresAt: nowMs() + 7 * Self.day, username: "me")) }
        await tr.addWatched("me", ScrobbleTarget(imdb: "tt0903747", tmdb: nil, movie: false, season: 2, episode: 5))
        await tr.addWatched("me", ScrobbleTarget(imdb: "tt0080684", tmdb: nil, movie: true))
        let all = sent.withLock { $0 }
        #expect(all.count == 4 && all.allSatisfy { $0.url.contains("/sync/history") })
        #expect(try JSON(parsing: all[0].bodyText) == ["shows": [["ids": ["imdb": "tt0903747"], "seasons": [["number": 2, "episodes": [["number": 5]]]]]]])
        let simkl = try JSON(parsing: all[1].bodyText)["shows"]?.array?.first?["seasons"]?.array?.first?["episodes"]?.array?.first
        #expect(simkl?["number"] == 5 && simkl?["watched_at"]?.string?.hasSuffix("Z") == true)
        #expect(try JSON(parsing: all[2].bodyText) == ["movies": [["ids": ["imdb": "tt0080684"]]]])
        await tr.addWatched("me", ScrobbleTarget(imdb: "tt1", tmdb: nil, movie: false), episodes: [.init(season: 2, episode: 1), .init(season: 1, episode: 1), .init(season: 1, episode: 2)])
        #expect(try JSON(parsing: sent.withLock { $0[4].bodyText }) == ["shows": [["ids": ["imdb": "tt1"], "seasons": [["number": 1, "episodes": [["number": 1], ["number": 2]]], ["number": 2, "episodes": [["number": 1]]]]]]])
    }
}

struct ScrobbleTests {
    @Test func targets() {
        #expect(ScrobbleTarget.of(type: "movie", id: "tt0080684", videoId: "tt0080684") == ScrobbleTarget(imdb: "tt0080684", tmdb: nil, movie: true))
        #expect(ScrobbleTarget.of(type: "movie", id: "tmdb:movie:11", videoId: "tmdb:movie:11") == ScrobbleTarget(imdb: nil, tmdb: 11, movie: true))
        #expect(ScrobbleTarget.of(type: "series", id: "tt0903747", videoId: "tt0903747:2:5") == ScrobbleTarget(imdb: "tt0903747", tmdb: nil, movie: false, season: 2, episode: 5))
        #expect(ScrobbleTarget.of(type: "series", id: "kitsu:1", videoId: "kitsu:1:3") == ScrobbleTarget(imdb: nil, tmdb: nil, movie: false, anime: AnimeEntry(scheme: "kitsu", id: 1, episode: 3)))
        #expect(ScrobbleTarget.of(type: "series", id: "tt0903747", videoId: "tt0903747") == nil)
    }

    func run(point: Double? = nil, _ block: (inout Scrobbler) -> Void) -> [String] {
        var sent: [String] = []
        var s = Scrobbler(point: point) { a, p in sent.append("\(a) \(Int(p))") }
        block(&s)
        return sent
    }

    @Test func playPauseLeave() {
        let dur = 3_600_000
        #expect(run { s in
            s.playing(360_000, dur); s.paused(720_000, dur); s.playing(720_000, dur); s.finished(1_800_000, dur); s.finished(1_800_000, dur)
        } == ["start 10", "pause 20", "start 20", "pause 50"])
    }

    @Test func aJumpIsToldOnceInHalfAMinute() {
        let dur = 3_600_000
        func jumps(_ resyncs: Bool) -> [String] {
            var sent: [String] = []
            var s = Scrobbler(resyncs: resyncs) { a, p in sent.append("\(a) \(Int(p))") }
            for (pos, at) in [(0, 0), (250, 250), (720_000, 500), (720_250, 750), (1_440_000, 1000), (1_469_000, 30_000), (2_160_000, 30_600)] {
                s.playing(pos, dur, now: 100_000 + at)
            }
            return sent
        }
        #expect(jumps(true) == ["start 0", "start 20", "start 60"])
        #expect(jumps(false) == ["start 0"])
    }

    @Test func watchedAtNinety() {
        let dur = 3_600_000
        #expect(run { s in s.playing(0, dur); s.finished(3_300_000, dur); s.finished(3_600_000, dur) } == ["start 0", "stop 100"])
        // Paused past 90% and then left: still marked watched.
        #expect(run { s in s.playing(0, dur); s.paused(3_420_000, dur); s.finished(3_420_000, dur) } == ["start 0", "pause 95", "stop 100"])
    }

    @Test func clipsAndUnplayedAreNotSent() {
        #expect(run { s in s.playing(0, 100_000); s.finished(100_000, 100_000) }.isEmpty)
        #expect(run { s in s.finished(3_500_000, 3_600_000) }.isEmpty)
    }

    @Test func aChosenPointDecidesWhatIsSentAsWatched() {
        let dur = 3_600_000
        func end(_ point: Double?, _ at: Double) -> String? {
            run(point: point) { s in s.playing(0, dur); s.finished(Int(Double(dur) * at), dur) }.last
        }
        #expect(end(0.6, 0.6) == "stop 100")
        #expect(end(0.6, 0.59) == "pause 59")
        #expect(end(1.0, 0.95) == "pause 95")
        #expect(end(1.0, 1.0) == "stop 100")
    }
}
