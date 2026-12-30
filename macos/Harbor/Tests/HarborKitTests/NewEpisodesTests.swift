import Foundation
import Testing
@testable import HarborKit

struct NewEpisodesTests {
    private let day = 86_400_000
    private let now = isoMs("2026-12-20T12:00:00.000Z")

    private func show(_ id: String, played: String?, type: String = "series") -> LibItem {
        LibItem(id: id, name: "Show \(id)", type: type, poster: "p-\(id)", mtime: "2026-01-01T00:00:00.000Z", state: LibState(lastWatched: played))
    }

    private func video(_ s: Int, _ e: Int, _ released: String?) -> Video {
        Video(id: "tt:\(s):\(e)", title: "Ep \(e)", season: s, episode: e, thumbnail: "t\(e)", released: released)
    }

    private func episodes(_ table: [String: [Video]], poster: String? = nil) -> @Sendable (LibItem) async -> ShowEpisodes? {
        { item in table[item.id].map { ShowEpisodes(videos: $0, poster: poster) } }
    }

    @Test func aShowsNewEpisodesAreThoseAfterItWasLastPlayedAndNotWatchedOrFuture() async {
        let item = show("tt1", played: "2026-12-10T00:00:00.000Z")
        let videos = [
            video(1, 1, "2026-12-01T00:00:00.000Z"),  // before the last play
            video(1, 2, "2026-12-12T00:00:00.000Z"),  // new
            video(1, 3, "2026-12-15T00:00:00.000Z"),  // new, but watched
            video(1, 4, "2026-12-19T00:00:00.000Z"),  // new
            video(1, 5, "2026-12-30T00:00:00.000Z"),  // not out yet
            video(0, 0, "2026-12-18T00:00:00.000Z"),  // not an episode
            video(1, 6, nil),
        ]
        let got = await NewEpisodes.find([item], now: now, zone: .gmt, episodesOf: episodes(["tt1": videos])) { _, _ in ["1:3"] }
        #expect(got.map(\.episode) == [4, 2])
        #expect(got[0].key == "tt1:1:4")
        #expect(got[0].seriesName == "Show tt1")
        #expect(got[0].poster == "p-tt1")
        #expect(got[0].still == "t4")
        #expect(got[0].title == "Ep 4")
    }

    @Test func nothingOlderThanFortyFiveDaysAndPageArtWinsOverTheItems() async {
        let item = show("tt1", played: "2026-01-01T00:00:00.000Z")
        let videos = [video(1, 1, "2026-11-04T12:00:00.000Z"), video(1, 2, "2026-11-06T12:00:00.000Z"), video(1, 3, "2026-11-05T12:00:00.000Z")]
        let got = await NewEpisodes.find([item], now: now, zone: .gmt, episodesOf: episodes(["tt1": videos], poster: "page")) { _, _ in [] }
        #expect(got.map(\.episode) == [2])
        #expect(got[0].poster == "page")
    }

    @Test func onlySeriesWithAnImdbIdAndAPlayTimeCount() async {
        let items = [show("tt1", played: nil), show("kitsu:1", played: "2026-12-01T00:00:00.000Z"), show("tt3", played: "2026-12-01T00:00:00.000Z", type: "movie")]
        let videos = [video(1, 1, "2026-12-15T00:00:00.000Z")]
        let got = await NewEpisodes.find(items, now: now, zone: .gmt, episodesOf: episodes(["tt1": videos, "kitsu:1": videos, "tt3": videos])) { _, _ in [] }
        // tt1 has no lastWatched: its item's own time (long before) stands
        #expect(got.map(\.seriesId) == ["tt1"])
    }

    @Test func theNewestComeFirstAndAtMostSixtyCards() async {
        let items = (0..<40).map { show("tt\($0)", played: "2026-12-01T00:00:00.000Z") }
        let videos = (1...2).map { video(1, $0, "2026-12-\(10 + $0)T00:00:00.000Z") }
        let got = await NewEpisodes.find(items, now: now, zone: .gmt, episodesOf: { _ in ShowEpisodes(videos: videos, poster: nil) }) { _, _ in [] }
        #expect(got.count == 60)
        #expect(got.prefix(40).allSatisfy { $0.episode == 2 })
        #expect(got[0].seriesId == "tt0")
    }

    @Test func theNextEpisodeDueSoonIsEachShowsOnly() async {
        let items = [show("tt1", played: nil), show("tt1", played: nil), show("tt2", played: nil)]
        let table: [String: [Video]] = [
            "tt1": [video(1, 3, "2026-12-29T00:00:00.000Z"), video(1, 2, "2026-12-22T00:00:00.000Z"), video(1, 1, "2026-12-01T00:00:00.000Z"), video(0, 1, "2026-12-21T00:00:00.000Z")],
            "tt2": [video(2, 1, "2026-12-21T00:00:00.000Z"), video(2, 2, "2027-03-01T00:00:00.000Z")],
        ]
        let got = await NewEpisodes.upcoming(items, now: now, zone: .gmt, episodesOf: episodes(table))
        #expect(got.map(\.key) == ["tt2:2:1", "tt1:1:2"])
    }

    @Test func lastPlayedIsStremiosOrTheItemsOwnTime() {
        #expect(NewEpisodes.lastWatchedMs(show("a", played: "2026-12-10T00:00:00.000Z")) == isoMs("2026-12-10T00:00:00.000Z"))
        #expect(NewEpisodes.lastWatchedMs(show("a", played: nil)) == isoMs("2026-01-01T00:00:00.000Z"))
        // An empty lastWatched is a time of 0, not a reason to look further.
        #expect(NewEpisodes.lastWatchedMs(show("a", played: "")) == nil)
        var bare = show("a", played: nil)
        bare.mtime = ""
        #expect(NewEpisodes.lastWatchedMs(bare) == nil)
    }

    @Test func dismissalsAreKeptPerProfileTheLastSixHundred() {
        let store = MemoryStore()
        #expect(NewEpisodes.dismissed(store, owner: "p").isEmpty)
        NewEpisodes.dismiss(store, owner: "p", keys: ["a", "b"])
        NewEpisodes.dismiss(store, owner: "p", keys: ["b", "c"])
        #expect(NewEpisodes.dismissed(store, owner: "p") == ["a", "b", "c"])
        #expect(store.string("newEpisodesDismissed.p") == "a\nb\nc")
        #expect(NewEpisodes.dismissed(store, owner: "q").isEmpty)
        NewEpisodes.dismiss(store, owner: "p", keys: (0..<700).map { "k\($0)" })
        let kept = NewEpisodes.dismissed(store, owner: "p")
        #expect(kept.count == 600)
        #expect(kept.contains("k699") && kept.contains("k100") && !kept.contains("k99"))
    }

    @Test func whenAnEpisodeComesInAFewWords() {
        let utc = TimeZone(identifier: "UTC")!
        let english = Locale(identifier: "en_US_POSIX")
        let now = isoMs("2026-12-20T23:30:00.000Z")
        func due(_ s: String, _ zone: TimeZone = utc) -> String { NewEpisodes.whenDue(isoMs(s), now: now, timeZone: zone, locale: english) }
        #expect(due("2026-12-20T23:59:00.000Z") == "Today")
        #expect(due("2026-12-19T01:00:00.000Z") == "Today")
        #expect(due("2026-12-21T00:10:00.000Z") == "Tomorrow")
        #expect(due("2026-12-25T10:00:00.000Z") == "Fri")
        #expect(due("2026-12-27T10:00:00.000Z") == "27 Dec")
        // A day is the viewer's, not UTC's: half past eleven at night in UTC is already tomorrow in Tokyo.
        #expect(due("2026-12-21T05:00:00.000Z", TimeZone(identifier: "Asia/Tokyo")!) == "Today")
        #expect(due("2026-12-21T05:00:00.000Z") == "Tomorrow")
    }
}
