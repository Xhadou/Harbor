import Foundation
import Testing
@testable import HarborKit

/// Which entry an episode is, against scripts/native-anime-entries-goldens.mjs.
struct AnimeEntriesTests {
    private func pair(_ j: JSON?) -> SeasonEpisode? { j?.array.flatMap { a in a.count == 2 ? SeasonEpisode(season: a[0].looseInt!, episode: a[1].looseInt!) : nil } }

    @Test func theEntryAndItsOwnNumber() async throws {
        let f = try fixture("anime-entries"), pages = f["pages"]!.object!, chains = f["sequels"]!.object!
        for a in f["asks"]!.array! {
            let base = a["base"].looseInt!, listed = pair(a["listed"])!, aired = pair(a["aired"])
            let http = StubHTTP { r in
                guard let q = URLComponents(string: r.url)?.queryItems?.first else { return HTTPResponse(404, "{}") }
                let key = switch q.name {
                case "imdb_id": String(base)
                case "anilist_id": pages.first { $0.value["mappings"]?["anilist_id"]?.looseInt == Int(q.value!) }?.key
                default: String?.none
                }
                return key.flatMap { pages[$0] }.map { HTTPResponse(200, $0.serialized) } ?? HTTPResponse(404, "{}")
            }
            let entries = AnimeEntries(http: http) { n in AnimeChain(chains["\(n)"]?.array?.compactMap(\.looseInt) ?? []) }
            let pairs = AniZip.pairs(listed: listed, aired: aired)
            #expect(pairs == a["pairs"]!.array!.compactMap { pair($0) })
            #expect(AniZip(pages["\(base)"]!.object!).number(pairs) == a["number"].looseInt)
            let got = await entries.at(["tt1"], videoId: "tt1:\(listed.season):\(listed.episode)", listed: listed, aired: aired)
            let want = a["entry"]?["id"]?.content
            #expect(got?.episode == a["entry"]?["episode"]?.looseInt, "\(a.serialized)")
            #expect(got.map { $0.ids.kitsu.map { "kitsu:\($0)" } ?? "anilist:\($0.ids.aniList ?? 0)" } == want)
        }
    }

    @Test func aTitleOfTheAnimeSitesIsItsOwnEntry() async {
        let http = StubHTTP { r in r.url.contains("kitsu_id=7") ? HTTPResponse(200, #"{"mappings":{"kitsu_id":7,"mal_id":70}}"#) : r.url.contains("relations.yuna.moe") ? HTTPResponse(200, #"{"kitsu":7,"anilist":77,"myanimelist":71}"#) : HTTPResponse(404, "{}") }
        let e = AnimeEntries(http: http) { _ in AnimeChain([]) }
        #expect(await e.at(["kitsu:7"], videoId: "kitsu:7:5", listed: SeasonEpisode(season: 1, episode: 5), aired: nil) == AnimeAt(ids: AnimeEntryIds(kitsu: 7, aniList: 77, mal: 70), episode: 5))
        #expect(await e.at(["tt9"], videoId: "tt9", listed: nil, aired: nil) == nil)
        // Another show's numbers are not this one's.
        let wrong = AnimeEntries(http: StubHTTP { r in r.url.contains("relations.yuna.moe") ? HTTPResponse(200, #"{"kitsu":11200,"anilist":21264,"myanimelist":31223}"#) : HTTPResponse(404, "{}") }) { _ in AnimeChain([]) }
        #expect(await wrong.at(["kitsu:7"], videoId: "kitsu:7:5", listed: nil, aired: nil)?.ids == AnimeEntryIds(kitsu: 7))
    }

    @Test func aHandfulOfTicksMovesEachEntryToItsFurthest() async throws {
        let pages = try fixture("anime-entries")["pages"]!.object!
        let e = AnimeEntries(http: StubHTTP { r in HTTPResponse(200, pages[r.url.contains("anilist_id=102") ? "2" : "1"]!.serialized) }) { _ in AnimeChain([102, 103]) }
        let videos = [(1, 11), (1, 12), (2, 1), (2, 2), (0, 1)].map { Video(id: "tt1:\($0.0):\($0.1)", season: $0.0, episode: $0.1) }
        let all = await e.furthest(["tt1"], videos)
        #expect(all.map(\.ids.mal) == [201, 202] && all.map(\.episode) == [12, 2])
        let part = await e.part(Meta(id: "tt1", type: "series", name: "", videos: videos), season: 2)
        #expect(part?.ids.aniList == 102 && part?.videos.map(\.key) == ["2:1", "2:2"])
    }
}

/// What the walk through a show's entries does when it can't see all of them.
struct AnimeChainTests {
    private func entries(down: Set<Int> = [], whole: Bool = true) throws -> AnimeEntries {
        let pages = try fixture("anime-entries")["pages"]!.object!
        return AnimeEntries(http: StubHTTP { r in
            let n = Int(r.url.split(separator: "=").last ?? "") ?? 40
            if down.contains(n) { return HTTPResponse(503, "") }
            return pages[r.url.contains("imdb_id") ? "40" : "\(n - 100)"].map { HTTPResponse(200, $0.serialized) } ?? HTTPResponse(404, "{}")
        }) { _ in AnimeChain([141, 142, 143, 144, 145, 146], whole: whole) }
    }
    private func at(_ e: AnimeEntries, _ s: Int, _ n: Int) async -> AnimeAt? { await e.at(["tt1"], videoId: "tt1:\(s):\(n)", listed: .init(season: s, episode: n), aired: nil) }

    @Test func aPageOutOfReachIsNoReasonToGuess() async throws {
        let e = try entries(down: [144])
        #expect(await at(e, 4, 1) == nil)
        #expect(await at(e, 5, 1) == nil)
        // What is found is certain all the same.
        #expect(await at(e, 4, 17)?.ids.mal == 245)
    }

    @Test func aChainWithGapsOnlyFinds() async throws {
        let e = try entries(whole: false)
        #expect(await at(e, 4, 1)?.ids.mal == 244)
        #expect(await at(e, 5, 1) == nil)
    }

    @Test func aSeasonOfTwoEntriesIsTickedByEach() async throws {
        let videos = [(3, 12), (3, 13), (4, 1)].map { Video(id: "tt1:\($0.0):\($0.1)", season: $0.0, episode: $0.1) }
        let all = try await entries().furthest(["tt1"], videos)
        #expect(all.map(\.ids.mal) == [242, 243, 244] && all.map(\.episode) == [12, 1, 1])
    }

    @Test func whatHasNoYearYetComesLast() async {
        func node(_ id: Int, _ year: String) -> String { #"{"relationType":"SEQUEL","node":{"id":\#(id),"format":"TV","seasonYear":\#(year)}}"# }
        let edges = [1: node(5, "null") + "," + node(2, "2020"), 2: node(3, "2021")]
        func ask(_ id: Int) -> JSON.Object? { try? JSON(parsing: #"{"relations":{"edges":[\#(edges[id] ?? "")]}}"#).object }
        #expect(await AnimeSequels.after(1, ask: ask) == AnimeChain([2, 3, 5]))
        #expect(await AnimeSequels.after(1) { $0 == 2 ? nil : ask($0) } == AnimeChain([2, 5], whole: false))
    }
}

/// AniList and MyAnimeList after an episode, against a list that remembers.
struct AnimeListKeeperTests {
    private struct Entry { var progress = 0, status = "CURRENT", again = 0 }

    private func keeper(_ entry: Entry?, total: Int = 12, down: Int = 0, _ said: Locked<[ListSync]>) async -> (AnimeListKeeper, Locked<Entry?>, Locked<[String]>) {
        let list = Locked(entry), wrote = Locked<[String]>([]), left = Locked(down)
        let tr = Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: StubHTTP { r in
            if left.withLock({ $0 -= 1; return $0 >= 0 }) { throw Unreachable() }
            let j = r.body.flatMap { try? JSON(parsing: $0) }, v = j?["variables"], q = j?["query"]?.content ?? ""
            if q.contains("Save") {
                let now = list.withLock { l -> Entry in
                    var e = l ?? Entry()
                    if let p = v?["progress"]?.looseInt { e.progress = p }
                    if let s = v?["status"]?.content { e.status = s }
                    if let n = v?["repeat"]?.looseInt { e.again = n; e.status = "COMPLETED" }
                    l = e
                    return e
                }
                wrote.withLock { $0.append("\(v?["mediaId"]?.looseInt ?? 0) \(now.status) \(now.progress) \(now.again)") }
                return HTTPResponse(200, #"{"data":{"SaveMediaListEntry":{"id":1,"progress":\#(now.progress),"status":"\#(now.status)"}}}"#)
            }
            let e = list.withLock { $0 }.map { #"{"id":1,"status":"\#($0.status)","progress":\#($0.progress),"repeat":\#($0.again)}"# } ?? "null"
            return HTTPResponse(200, #"{"data":{"Media":{"id":5,"episodes":\#(total),"format":"TV","mediaListEntry":\#(e),"relations":{"edges":[]}}}}"#)
        }, sleep: { _ in })
        await tr.save("me", .aniList, TrackerSession(access: "a", refresh: nil, expiresAt: nowMs() + 30 * 86_400_000, username: "me", userId: 1))
        return (AnimeListKeeper(tr, store: MemoryStore(), sleep: { _ in }) { _, e in said.withLock { $0.append(e) } }, list, wrote)
    }
    private let at = AnimeAt(ids: AnimeEntryIds(kitsu: 4, aniList: 5), episode: 3)

    @Test func anEpisodeWatchedIsWrittenOnceAndSaid() async {
        let said = Locked<[ListSync]>([]), (k, _, wrote) = await keeper(Entry(progress: 2), said)
        await k.watched("me", .aniList, at, title: "S", countRewatches: true)
        await k.watched("me", .aniList, at, title: "S", countRewatches: true)
        #expect(wrote.withLock { $0 } == ["5 CURRENT 3 0"])
        #expect(said.withLock { $0 } == [.syncing(title: "S", episode: 3, rewatch: false), .done(title: "S", episode: 3, rewatch: false)])
    }

    @Test func aListFurtherOnIsNeverTakenBack() async {
        let (k, list, wrote) = await keeper(Entry(progress: 9), Locked([]))
        await k.watched("me", .aniList, at, title: "S", countRewatches: true)
        #expect(wrote.withLock { $0.isEmpty } && list.withLock { $0?.progress } == 9)
    }

    @Test func onlyWhatWasPlannedOrMissingTurnsToWatching() async {
        for (entry, says) in [(Entry?.none, true), (Entry(status: "PLANNING"), true), (Entry(progress: 12, status: "COMPLETED"), false), (Entry(progress: 3, status: "PAUSED"), false)] {
            let said = Locked<[ListSync]>([]), (k, list, _) = await keeper(entry, said)
            await k.watching("me", .aniList, at.ids, title: "S")
            #expect(said.withLock { $0 } == (says ? [.watching(title: "S")] : []))
            #expect(list.withLock { $0?.status } == (says ? "CURRENT" : entry?.status))
        }
    }

    @Test func whatCannotBeReachedIsTriedAgain() async {
        let said = Locked<[ListSync]>([]), (k, list, _) = await keeper(Entry(progress: 2), down: 1, said)
        await k.watched("me", .aniList, at, title: "S", countRewatches: true)
        #expect(list.withLock { $0?.progress } == 3)
        #expect(said.withLock { $0.first } == .failed(title: "S", unreachable: true) && said.withLock { $0.last } == .done(title: "S", episode: 3, rewatch: false))
    }

    @Test func aProfileWithoutTheListIsLeftAlone() async {
        let (k, _, wrote) = await keeper(nil, Locked([]))
        await k.watched("kid", .aniList, at, title: "S", countRewatches: true)
        await k.watched("me", .mal, at, title: "S", countRewatches: true)
        #expect(wrote.withLock { $0.isEmpty } || wrote.withLock { $0 } == ["5 CURRENT 3 0"])
    }
}

struct WatchedElsewhereTests {
    private let trakt = JSON.parse(#"""
    [{"type":"episode","watched_at":"2026-12-20T10:00:00Z","show":{"title":"S","ids":{"imdb":"tt1","tmdb":5}},"episode":{"season":1,"number":2}},
     {"type":"episode","watched_at":"2026-12-19T10:00:00Z","show":{"title":"S","ids":{"tmdb":5}},"episode":{"season":2,"number":1}},
     {"type":"episode","watched_at":"2026-12-18T10:00:00Z","show":{"title":"Other","ids":{"imdb":"tt2"}},"episode":{"season":1,"number":1}},
     {"type":"movie","watched_at":"2026-12-17T10:00:00Z","movie":{"title":"F","ids":{"imdb":"tt3"}}}]
    """#).array!.compactMap(TraktSeen.init)
    private let simkl = SimklSeen(JSON.parse(#"""
    {"shows":[{"show":{"ids":{"simkl":1,"imdb":"tt1","tmdb":"5"}},"seasons":[{"number":1,"episodes":[{"number":3,"watched_at":"2026-01-01"},{"number":4}]}]}],
     "anime":[{"show":{"ids":{"simkl":2,"imdb":"tt9","mal":"40","kitsu":"41"}},"seasons":[{"number":1,"episodes":[{"number":1,"watched_at":"2026-01-01","tvdb":{"season":2,"episode":1}}]}]}]}
    """#))

    private func show(_ id: String, _ at: [(Int, Int)], imdb: String? = nil) -> Meta {
        Meta(id: id, type: "series", name: "", imdbId: imdb, videos: at.map { Video(id: "\(id):\($0.0):\($0.1)", season: $0.0, episode: $0.1) })
    }

    @Test func historyCountsForItsOwnShowOnly() {
        #expect(trakt.count == 4)
        let all = [(1, 1), (1, 2), (1, 3), (1, 4), (2, 1)]
        #expect(WatchedElsewhere.keys(show("tt1", all), trakt: trakt, simkl: simkl) == ["1:2", "1:3"])
        #expect(WatchedElsewhere.keys(show("tmdb:tv:5", all), trakt: trakt, simkl: simkl) == ["1:2", "1:3", "2:1"])
        #expect(WatchedElsewhere.keys(show("tt7", all), trakt: trakt, simkl: simkl).isEmpty)
    }

    @Test func anAnimeCountsBySeasonOnItsShowAndByNumberOnItsOwnPage() {
        #expect(WatchedElsewhere.keys(show("tt9", [(1, 1), (2, 1)]), trakt: [], simkl: simkl) == ["2:1"])
        let own = Meta(id: "kitsu:41", type: "series", name: "", videos: [Video(id: "kitsu:41:1", season: 1, episode: 1), Video(id: "kitsu:41:2", season: 1, episode: 2)])
        #expect(WatchedElsewhere.keys(own, trakt: [], simkl: simkl) == ["1:1"])
    }

    @Test func aCountIsTheFirstEpisodesThatAreOut() {
        let videos = (1...5).map { Video(id: "tt1:1:\($0)", season: 1, episode: $0, released: $0 < 5 ? "2020-01-0\($0)T00:00:00Z" : "2099-01-01T00:00:00Z") }
        func seen(_ n: Int, done: Bool = false, total: Int? = 5) -> Int { countedEpisodes(videos, progress: n, completed: done, total: total, now: nowMs()).count }
        #expect(seen(2) == 2 && seen(9) == 4 && seen(0) == 0 && seen(0, done: true) == 4 && seen(0, done: true, total: 3) == 3 && seen(3, total: nil) == 3)
    }

    @Test func whatWasTakenOffHereStaysOff() {
        let store = MemoryStore(), book = TakenOff(store, profile: "me"), e = SeasonEpisode(season: 1, episode: 2)
        book.set("tt1", [e], off: true, now: 5)
        #expect(withElsewhere(["1:1"], ["1:2", "1:3"], ids: ["tmdb:tv:5", "tt1"], off: Set(book.all.keys)) == ["1:1", "1:3"])
        #expect(TakenOff(store, profile: "kid").all.isEmpty)
        TakenOff(store, profile: "me").set("tt1", [e], off: false, now: 6)
        #expect(withElsewhere([], ["1:2"], ids: ["tt1"], off: Set(book.all.keys)) == ["1:2"])
        // The profile's own tick isn't the trackers' to take off.
        #expect(withElsewhere(["1:2"], [], ids: ["tt1"], off: ["tt1|1|2"]) == ["1:2"])
    }
}
