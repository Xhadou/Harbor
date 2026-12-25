import Foundation
@testable import HarborKit
import Testing

/// What is watched once a tracker refused its token, on the Mac and on the phone: it waits for that account's next token.
struct RefusedTokenTests {
    /// The four of them, which take only the token "new" and renew none.
    private final class Site: HTTPClient {
        struct State {
            var renewal = HTTPResponse(400, #"{"error":"invalid_grant"}"#), taken: Set<String> = ["Bearer new"]
            /// Happens while a renewal is on its way.
            var meanwhile: (@Sendable () async -> Void)?
            var name = "sam", again = false, times = 0, seen = 0, status = "", told: [String] = [], asked = 0
        }
        let state = Locked(State())
        var told: [String] { state.withLock { $0.told } }

        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            let path = URL(string: r.url)!.path, text = r.bodyText, list = r.url.contains("graphql")
            if path.hasSuffix("/token") {
                if let first = state.withLock({ s in defer { s.meanwhile = nil }; return s.meanwhile }) { await first() }
                return state.withLock { $0.renewal }
            }
            return state.withLock { s in
                s.asked += 1
                // AniList's way of refusing a token.
                guard s.taken.contains(r.headers["Authorization"] ?? "") else { return list ? HTTPResponse(400, #"{"errors":[{"message":"Invalid token","status":400}]}"#) : HTTPResponse(401, "{}") }
                if path.hasSuffix("/users/me") { return HTTPResponse(200, #"{"username":"\#(s.name)"}"#) }
                if path.hasSuffix("/users/@me") { return HTTPResponse(200, #"{"name":"\#(s.name)"}"#) }
                if path.hasSuffix("/users/settings") { return HTTPResponse(200, #"{"user":{"name":"\#(s.name)"}}"#) }
                if list {
                    let v = r.body.flatMap { try? JSON(parsing: $0) }?["variables"]
                    if text.contains("Viewer") { return HTTPResponse(200, #"{"data":{"Viewer":{"id":1,"name":"\#(s.name)"}}}"#) }
                    if text.contains("Save") {
                        s.seen = v?["progress"]?.looseInt ?? s.seen
                        s.status = "watching"
                        s.told.append("\(s.status) \(s.seen)")
                        return HTTPResponse(200, #"{"data":{"SaveMediaListEntry":{"id":1,"progress":\#(s.seen),"status":"CURRENT"}}}"#)
                    }
                    let entry = s.status.isEmpty ? "null" : #"{"id":1,"status":"CURRENT","progress":\#(s.seen),"repeat":0}"#
                    return HTTPResponse(200, #"{"data":{"Media":{"id":5,"episodes":12,"format":"TV","mediaListEntry":\#(entry),"relations":{"edges":[]}}}}"#)
                }
                if path.contains("/anime/") {
                    if r.method == "PATCH" {
                        let f = URLComponents(string: "?" + text)!.queryItems!
                        s.seen = f.first { $0.name == "num_watched_episodes" }?.value.flatMap(Int.init) ?? s.seen
                        s.status = f.first { $0.name == "status" }?.value ?? s.status
                        s.again = f.first { $0.name == "is_rewatching" }.map { $0.value == "true" } ?? s.again
                        s.times = f.first { $0.name == "num_times_rewatched" }?.value.flatMap(Int.init) ?? s.times
                        s.told.append("\(s.status) \(s.seen)")
                        return HTTPResponse(200, #"{"num_episodes_watched":\#(s.seen)}"#)
                    }
                    return HTTPResponse(200, s.status.isEmpty ? #"{"num_episodes":12}"# : #"{"num_episodes":12,"my_list_status":{"status":"\#(s.status)","num_episodes_watched":\#(s.seen),"is_rewatching":\#(s.again),"num_times_rewatched":\#(s.times)}}"#)
                }
                s.told.append("\(path.split(separator: "/").last!) \(["tt1", "tt2", "tt3"].filter(text.contains).joined(separator: "+"))")
                return HTTPResponse(201, "{}")
            }
        }
    }

    private let store = MemoryStore(), secrets = MemoryStore(), site = Site()

    private func trackers() -> Trackers {
        Trackers(store: store, secrets: secrets, version: "test", primary: { "me" }, http: site, malApp: "ours", sleep: { _ in })
    }
    private func keeper(_ tr: Trackers) -> AnimeListKeeper { AnimeListKeeper(tr, store: store, sleep: { _ in }) { _, _ in } }
    private func session(_ access: String, _ name: String? = "sam") -> TrackerSession { TrackerSession(access: access, refresh: "r-\(access)", expiresAt: nowMs() + 30 * 86_400_000, username: name, userId: 1) }
    /// What the account brings from another device; nil: signed out there.
    private func comes(_ tr: Trackers, _ t: Tracker, _ s: TrackerSession?) async {
        _ = await tr.merge("me", incoming: [t.key: SigninEntry(t: nowMs() + 5000, v: s.map { MacSession.encode(t, $0, malApp: "ours") })], incomingChoices: [:])
    }
    private func film(_ id: String) -> ScrobbleTarget { ScrobbleTarget(imdb: id, tmdb: nil, movie: true) }
    private func at(_ e: Int) -> AnimeAt { AnimeAt(ids: AnimeEntryIds(aniList: 5, mal: 5), episode: e) }
    private var waits: Bool { store.string("scrobblesWaiting.v1").map { $0 != "[]" } ?? false || store.keys.contains("animeLists.waiting.v1") }

    enum Next: CaseIterable, Sendable { case renewed, signedOut, another, anotherByHand, sameByHand }
    private func happens(_ next: Next, _ tr: Trackers, _ t: Tracker) async {
        switch next {
        case .renewed: await comes(tr, t, session("new"))
        case .signedOut: await comes(tr, t, nil)
        case .another: await comes(tr, t, session("new", "lea"))
        case .anotherByHand: await tr.save("me", t, session("new", "lea"))
        case .sameByHand: await tr.save("me", t, session("new"))
        }
    }

    // MARK: Trakt and Simkl

    /// Refused as the film begins, over by its end, and another film after that. The app is ended before the token comes.
    @Test(arguments: [Tracker.trakt, .simkl], Next.allCases) func aFilmThatEndsAfterTheRefusalWaits(_ t: Tracker, _ next: Next) async {
        var tr = trackers()
        await tr.save("me", t, session("old"))
        #expect(await tr.scrobble("me", t, action: "start", target: film("tt1"), progress: 1) == .failed)
        #expect(await tr.isLost("me", t) && !waits)
        let asked = site.state.withLock { $0.asked }
        // Not far enough to count.
        #expect(await tr.scrobble("me", t, action: "pause", target: film("tt3"), progress: 40) == .notSent && !waits)
        for id in ["tt1", "tt2", "tt2"] { #expect(await tr.scrobble("me", t, action: "stop", target: film(id), progress: 100) == .failed) }
        #expect(waits && site.state.withLock { $0.asked } == asked)
        tr = trackers()
        await tr.sendWaiting("me", t)
        #expect(await !tr.anyWaiting("me"))
        #expect(waits && site.told.isEmpty)
        await happens(next, tr, t)
        await tr.sendWaiting("me", t)
        await tr.sendWaiting("me", t)
        let word = t == .trakt ? "stop" : "history"
        #expect(site.told.sorted() == (next == .renewed || next == .sameByHand ? ["\(word) tt1", "\(word) tt2"] : []))
        #expect(!waits)
    }

    @Test(arguments: [Tracker.trakt, .simkl]) func ticksByHandWaitToo(_ t: Tracker) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        await tr.addWatched("me", film("tt1"))
        #expect(await tr.isLost("me", t))
        await tr.addWatched("me", film("tt2"))
        await comes(tr, t, session("new"))
        await tr.sendWaiting("me", t)
        #expect(site.told.count == 2 && site.told.contains { $0.hasSuffix("tt1") } && site.told.contains { $0.hasSuffix("tt2") } && !waits)
    }

    @Test(arguments: [Tracker.trakt, .simkl]) func afterASignOutByHandNothingIsNoted(_ t: Tracker) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        _ = await tr.scrobble("me", t, action: "stop", target: film("tt1"), progress: 100)
        #expect(waits)
        await tr.disconnect("me", t)
        #expect(!waits)
        #expect(await tr.scrobble("me", t, action: "stop", target: film("tt2"), progress: 100) == .notSent)
        await tr.addWatched("me", film("tt2"))
        #expect(!waits)
        await tr.save("me", t, session("new"))
        await tr.sendWaiting("me", t)
        #expect(site.told.isEmpty)
    }

    /// A long show ticked by hand doesn't push out the film that was watched before it.
    @Test(arguments: [Tracker.trakt, .simkl]) func manyTicksLeaveTheFilm(_ t: Tracker) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        for id in ["tt1"] { _ = await tr.scrobble("me", t, action: "stop", target: film(id), progress: 100) }
        await tr.addWatched("me", ScrobbleTarget(imdb: "tt3", tmdb: nil, movie: false), episodes: (1...60).map { SeasonEpisode(season: 1, episode: $0) })
        await comes(tr, t, session("new"))
        await tr.sendWaiting("me", t)
        #expect(site.told.contains { $0.hasSuffix("tt1") } && site.told.count == 61 && !waits)
    }

    /// A rewatch under way goes on with what waited; one that is over is no new one.
    @Test(arguments: [true, false]) func aRewatchGoesOnWithWhatWaited(_ under: Bool) async {
        site.state.withLock { $0.status = under ? "watching" : "completed"; $0.again = under; $0.seen = under ? 9 : 12 }
        let tr = trackers(), k = keeper(tr)
        await tr.save("me", .mal, session("old"))
        for e in 10...12 { await k.watched("me", .mal, at(e), title: "Show", countRewatches: true) }
        #expect(waits && site.told.isEmpty)
        await comes(tr, .mal, session("new"))
        // Two rounds at once, as from the opening and from Sync now.
        async let one = k.sendWaiting("me"), two = k.sendWaiting("me")
        _ = await (one, two)
        _ = await k.sendWaiting("me")
        let s = site.state.withLock { $0 }
        #expect(!waits && s.seen == 12 && s.status == "completed" && !s.again && s.times == (under ? 1 : 0) && s.told.isEmpty == !under)
    }

    /// The phone's opening and Settings' Sync now at the same moment.
    @Test(arguments: [Tracker.trakt, .simkl]) func whatIsOnItsWayIsNotSentASecondTime(_ t: Tracker) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        for id in ["tt1", "tt2"] { _ = await tr.scrobble("me", t, action: "stop", target: film(id), progress: 100) }
        await comes(tr, t, session("new"))
        await withTaskGroup(of: Void.self) { g in for _ in 0..<4 { g.addTask { await tr.sendWaiting("me", t) } } }
        await tr.sendWaiting("me", t)
        #expect(site.told.count == 2 && !waits)
    }

    // MARK: The lists

    /// At the start it is said to be watched, at its end the episode; nothing is asked of the site while there is no token.
    @Test(arguments: [Tracker.mal, .aniList], Next.allCases) func anEpisodeThatEndsAfterTheRefusalWaits(_ t: Tracker, _ next: Next) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        let k = keeper(tr)
        await k.watching("me", t, at(3).ids, title: "S")
        #expect(await tr.isLost("me", t) == (t == .mal))
        await k.watched("me", t, at(3), title: "S", countRewatches: true)
        await k.watched("me", t, at(4), title: "S", countRewatches: true)
        #expect(waits && site.told.isEmpty)
        let again = keeper(tr)
        #expect(await again.sendWaiting("me"))
        #expect(waits)
        await happens(next, tr, t)
        for _ in 0..<2 { #expect(await again.sendWaiting("me")) }
        #expect(site.told == (next == .renewed || next == .sameByHand ? ["watching 0", "watching 3", "watching 4"] : []))
        #expect(!waits)
    }

    /// The TV was further by the time its token came here.
    @Test(arguments: [Tracker.mal, .aniList]) func aListThatWentOnIsNotTakenBack(_ t: Tracker) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        await keeper(tr).watching("me", t, at(3).ids, title: "S")
        await keeper(tr).watched("me", t, at(3), title: "S", countRewatches: true)
        site.state.withLock { $0.seen = 7; $0.status = "watching" }
        await comes(tr, t, session("new"))
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(site.told.isEmpty && !waits && site.state.withLock { $0.seen } == 7)
    }

    @Test(arguments: [Tracker.mal, .aniList]) func afterASignOutByHandNoEpisodeIsNoted(_ t: Tracker) async {
        let tr = trackers(), k = keeper(tr)
        await tr.save("me", t, session("old"))
        await k.watching("me", t, at(3).ids, title: "S")
        await tr.disconnect("me", t)
        #expect(await k.sendWaiting("me"))
        #expect(!waits)
        await k.watched("me", t, at(3), title: "S", countRewatches: true)
        #expect(!waits)
    }

    // MARK: Whose it is

    /// The new sign-in was kept without its name: the site says whose it is.
    @Test(arguments: Tracker.allCases, [true, false]) func aSignInWithoutANameIsAskedForIt(_ t: Tracker, _ same: Bool) async {
        let tr = trackers(), k = keeper(tr)
        await tr.save("me", t, session("old"))
        if t.anime { await k.watched("me", t, at(3), title: "S", countRewatches: true) } else { _ = await tr.scrobble("me", t, action: "stop", target: film("tt1"), progress: 100) }
        #expect(waits)
        site.state.withLock { $0.name = same ? "sam" : "lea" }
        await tr.save("me", t, session("new", nil))
        if t.anime { #expect(await k.sendWaiting("me")) } else { await tr.sendWaiting("me", t) }
        #expect(site.told.count == (same ? 1 : 0) && !waits)
    }

    /// Nobody knows whose the old one was.
    @Test func whatHasNoNameIsNotGivenToSomebodyWithOne() async {
        let tr = trackers()
        await tr.save("me", .trakt, session("old", nil))
        for a in ["start", "stop"] { _ = await tr.scrobble("me", .trakt, action: a, target: film("tt1"), progress: 100) }
        #expect(waits)
        await tr.save("me", .trakt, session("new", "lea"))
        await tr.sendWaiting("me", .trakt)
        #expect(site.told.isEmpty && !waits)
    }

    // MARK: While a renewal is on its way

    /// Signed out by hand meanwhile: that is no refusal, and a renewal that comes through doesn't sign in again.
    @Test(arguments: [Tracker.trakt, .simkl, .mal], [true, false]) func aSignOutDuringARenewalStands(_ t: Tracker, _ good: Bool) async {
        let tr = trackers()
        await tr.save("me", t, session("old"))
        site.state.withLock {
            if good { $0.renewal = HTTPResponse(200, #"{"access_token":"new","refresh_token":"r2","expires_in":604800}"#) }
            $0.meanwhile = { await tr.disconnect("me", t) }
        }
        _ = try? await tr.ask("me", t, "GET", "/anything")
        #expect(await tr.session("me", t) == nil)
        #expect(await !tr.isLost("me", t))
    }

    /// The newer token came with the account just then: it isn't thrown out with the old one.
    @Test(arguments: [Tracker.trakt, .simkl, .mal]) func aTokenThatComesDuringTheRefusalStays(_ t: Tracker) async throws {
        let tr = trackers(), next = MacSession.encode(t, session("new"), malApp: "ours")
        await tr.save("me", t, session("old"))
        site.state.withLock { $0.meanwhile = { _ = await tr.merge("me", incoming: [t.key: SigninEntry(t: nowMs() + 5000, v: next)], incomingChoices: [:]) } }
        _ = try await tr.ask("me", t, "GET", "/anime/5")
        #expect(await tr.session("me", t)?.access == "new")
    }
}
