import Testing
@testable import HarborKit

struct AnimeListsTests {
    private func plan(_ entry: ListEntry?, _ total: Int, _ ep: Int, rewatches: Bool = true, finishedAt: Int? = nil) -> ListWrite? {
        ListPlan.progress(entry, total: total, episode: ep, countRewatches: rewatches, finishedAt: finishedAt)
    }

    @Test func malRenewalAsksMalDirectlyWithoutASecret() {
        #expect(malRefreshForm(clientId: "ours", refresh: "old-refresh") == "client_id=ours&grant_type=refresh_token&refresh_token=old-refresh")
    }

    @Test func formValuesAreEncodedAsOkHttpDoes() {
        #expect(malRefreshForm(clientId: "a b", refresh: "x+y%z/é&=") == "client_id=a%20b&grant_type=refresh_token&refresh_token=x%2By%25z%2F%C3%A9%26%3D")
        #expect(formEncoded([("k", "~!*'()-._")]) == "k=%7E%21*%27%28%29-._")
        #expect(formEncoded([("k", "\n\u{7F}")]) == "k=%0A%7F")
    }

    @Test func targets() {
        #expect(AnimeTarget.of("kitsu:42:8") == AnimeTarget(kitsu: 42, episode: 8))
        #expect(AnimeTarget.of("kitsu:42") == AnimeTarget(kitsu: 42, episode: 1))
        #expect(AnimeTarget.of("kitsu:42:0") == nil)
        #expect(AnimeTarget.of("tt0903747:1:2") == nil)
        #expect(AnimeTarget.of("kitsu:x:2") == nil)
        #expect(AnimeTarget.of("kitsu:") == nil)
        #expect(AnimeTarget.of("kitsu:42:") == nil)
        #expect(AnimeTarget.of("kitsu:42:1:9") == AnimeTarget(kitsu: 42, episode: 9))
    }

    @Test func firstWatch() {
        // Not on the list, planned or watching: the episode goes forward, completed at the last.
        #expect(plan(nil, 12, 3) == .progress(episode: 3, completed: false))
        #expect(plan(ListEntry(progress: 0, planning: true), 12, 3) == .progress(episode: 3, completed: false))
        #expect(plan(ListEntry(progress: 11), 12, 12) == .progress(episode: 12, completed: true))
        // A count not yet known never completes it.
        #expect(plan(ListEntry(progress: 29), 0, 30) == .progress(episode: 30, completed: false))
        // Never backwards, and the same episode again writes nothing.
        #expect(plan(ListEntry(progress: 5), 12, 5) == nil)
        #expect(plan(ListEntry(progress: 7), 12, 4) == nil)
        #expect(plan(nil, 12, 0) == nil)
    }

    @Test func beyondTheEntry() {
        #expect(plan(ListEntry(progress: 3), 12, 13) == .beyond)
        // Even a finished one, where AniList then looks for the later cour.
        #expect(plan(ListEntry(progress: 12, completed: true), 12, 14) == .beyond)
    }

    @Test func rewatches() {
        let done = ListEntry(progress: 12, completed: true, repeatCount: 1)
        // A finished title watched again starts a rewatch from that episode, below the old progress.
        #expect(plan(done, 12, 2) == .rewatch(episode: 2))
        // Off: the finished entry stays as it is.
        #expect(plan(done, 12, 2, rewatches: false) == nil)
        let again = ListEntry(progress: 4, rewatching: true, repeatCount: 1)
        #expect(plan(again, 12, 5) == .rewatch(episode: 5))
        #expect(plan(again, 12, 4) == nil)
        #expect(plan(again, 12, 3) == nil)
        // The last episode of a rewatch completes it, one more rewatch counted.
        #expect(plan(again, 12, 12) == .rewatchDone(episode: 12, times: 2))
        // A count not yet known can't finish a rewatch.
        #expect(plan(ListEntry(progress: 4, rewatching: true), 0, 30) == .rewatch(episode: 30))
    }

    @Test func finaleReplayIsNoRewatch() {
        let done = ListEntry(progress: 12, completed: true)
        // Completed here at 12: the finale again writes nothing, an earlier episode starts a rewatch.
        #expect(plan(done, 12, 12, finishedAt: 12) == nil)
        #expect(plan(done, 12, 3, finishedAt: 12) == .rewatch(episode: 3))
        // Completed elsewhere: the finale again starts one.
        #expect(plan(done, 12, 12) == .rewatch(episode: 12))
    }

    @Test func watching() {
        #expect(ListPlan.marksWatching(nil, total: 12))
        #expect(ListPlan.marksWatching(ListEntry(progress: 0, planning: true), total: 12))
        #expect(!ListPlan.marksWatching(ListEntry(progress: 12, planning: true), total: 12))
        #expect(!ListPlan.marksWatching(ListEntry(progress: 3), total: 12))
        #expect(!ListPlan.marksWatching(ListEntry(progress: 12, completed: true), total: 12))
    }

    @Test func once() {
        let sent = Sent()
        var w = AnimeWatch { sent.values.append($0) }
        let dur = 1_440_000
        w.at(60_000, dur)
        w.at(120_000, dur); w.at(300_000, dur)
        w.at(1_010_000, dur); w.at(1_440_000, dur)
        #expect(sent.values == [false, true])
        // Joined past 70%: straight to the episode.
        let late = Sent()
        var l = AnimeWatch { late.values.append($0) }
        l.at(1_200_000, dur); l.at(1_300_000, dur)
        #expect(late.values == [true])
    }

    @Test func anilistAuth() {
        #expect(ListPlan.anilistAuthError(code: 401, body: ""))
        #expect(ListPlan.anilistAuthError(code: 400, body: #"{"errors":[{"message":"Invalid token"}]}"#))
        #expect(ListPlan.anilistAuthError(code: 200, body: #"{"errors":[{"message":"Token has expired."}]}"#))
        #expect(!ListPlan.anilistAuthError(code: 400, body: #"{"errors":[{"message":"Validation"}]}"#))
        #expect(!ListPlan.anilistAuthError(code: 500, body: #"{"errors":[{"message":"Invalid token"}]}"#))
        #expect(!ListPlan.anilistAuthError(code: 200, body: #"{"data":{}}"#))
    }

    @Test func kitsuMappings() throws {
        let o = try JSON(parsing: """
            {"data":[{"attributes":{"externalSite":"anidb","externalId":"1"}},
            {"attributes":{"externalSite":"myanimelist/anime","externalId":"5114"}},
            {"attributes":{"externalSite":"anilist/anime","externalId":"5114"}}]}
            """).object!
        let got = ListPlan.kitsuMappings(o)
        #expect(got.mal == 5114)
        #expect(got.anilist == 5114)
    }

    @Test func splitCours() async {
        // 24 + 12 + 13: episode 40 is the third cour's 4th.
        let third = MediaNode(id: 3, episodes: 13, finished: true, entry: ListEntry(progress: 1))
        let second = MediaNode(id: 2, episodes: 12, finished: true, entry: nil, sequel: MediaNode(id: 3, episodes: 13, finished: true, entry: ListEntry(progress: 1)))
        let first = MediaNode(id: 1, episodes: 24, finished: true, entry: ListEntry(progress: 24, completed: true), sequel: MediaNode(id: 2, episodes: 12, finished: true, entry: nil))
        let got = await splitEntry(first, target: 40) { $0 == 2 ? second : third }
        #expect(got == SplitEntry(mediaId: 3, episode: 4, total: 13, entry: ListEntry(progress: 1)))
        #expect(await splitEntry(first, target: 30) { _ in nil } == SplitEntry(mediaId: 2, episode: 6, total: 12, entry: nil))
        // An airing entry may not have its whole count yet: no hop.
        #expect(await splitEntry(first.with(finished: false), target: 30) { _ in nil } == nil)
        #expect(await splitEntry(first.with(sequel: .some(nil)), target: 30) { _ in nil } == nil)
    }

    @Test func aChosenPointMovesWhenTheEpisodeCounts() {
        let dur = 1_440_000
        func sentAt(_ point: Double?, _ share: Double) -> [Bool] {
            let sent = Sent()
            var w = AnimeWatch(point: point) { sent.values.append($0) }
            w.at(Num.javaRound(Double(dur) * share), dur)
            return sent.values
        }
        #expect(sentAt(nil, 0.7) == [true])
        #expect(sentAt(0.9, 0.85) == [false])
        #expect(sentAt(0.5, 0.5) == [true])
    }

    // MARK: beyond the TV's own tests

    @Test func theEntryAndTotalInMalsAnswer() throws {
        let o = try JSON(parsing: #"{"num_episodes":12,"my_list_status":{"status":"plan_to_watch","num_episodes_watched":0,"is_rewatching":"true","num_times_rewatched":2}}"#).object!
        let (total, entry) = ListPlan.malEntry(o)
        #expect(total == 12)
        #expect(entry == ListEntry(progress: 0, completed: false, rewatching: true, planning: true, repeatCount: 2))
        #expect(ListPlan.malEntry(try JSON(parsing: "{}").object!) == (0, nil))
        for (word, shelved) in [("dropped", true), ("on_hold", true), ("watching", false)] {
            #expect(ListPlan.malEntry(["my_list_status": ["status": .string(word)]]).entry?.shelved == (shelved ? word : nil))
        }
        #expect(ListPlan.malSavedEpisodes(try JSON(parsing: #"{"num_episodes_watched":5}"#).object!) == 5)
    }

    @Test func aniListMediaWithItsFirstSequel() throws {
        let o = try JSON(parsing: """
            {"id":10,"episodes":24,"status":"FINISHED","mediaListEntry":{"progress":24,"status":"COMPLETED","repeat":1},
             "relations":{"edges":[{"relationType":"PREQUEL","node":{"id":9}},{"relationType":"SEQUEL","node":{"episodes":1}},
              {"relationType":"SEQUEL","node":{"id":11,"episodes":12,"status":"RELEASING","mediaListEntry":{"progress":3,"status":"PLANNING"}}}]}}
            """).object!
        let node = ListPlan.mediaNode(o)
        #expect(node == MediaNode(
            id: 10, episodes: 24, finished: true, entry: ListEntry(progress: 24, completed: true, repeatCount: 1),
            sequel: MediaNode(id: 11, episodes: 12, finished: false, entry: ListEntry(progress: 3, planning: true))
        ))
        #expect(ListPlan.mediaNode(try JSON(parsing: #"{"episodes":3}"#).object!) == nil)
        #expect(ListPlan.mediaNode(["id": 1, "mediaListEntry": ["status": "PAUSED"]])?.entry?.shelved == "PAUSED")
        #expect(ListPlan.savedProgress(try JSON(parsing: #"{"SaveMediaListEntry":{"progress":4}}"#).object) == 4)
        #expect(ListPlan.savedProgress(nil) == nil)
    }

    @Test func idsFromArmThenKitsuMappings() throws {
        let arm = try JSON(parsing: #"{"mal":7,"anilist":null}"#).object
        let ids = ListPlan.ids(arm: arm)
        #expect(ids.mal == 7)
        #expect(ids.anilist == nil)
        let mappings = try JSON(parsing: #"{"data":[{"attributes":{"externalSite":"anilist/anime","externalId":"99"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"8"}}]}"#).object
        let completed = ListPlan.completing(ids, mappings: mappings)
        #expect(completed.mal == 7)
        #expect(completed.anilist == 99)
        #expect(ListPlan.ids(arm: nil).mal == nil)
    }

    @Test func finishesAreRememberedAcrossRestartsForMultiEpisodeTitlesOnly() {
        let store = MemoryStore()
        let finished = FinishedEpisodes(store)
        let series = FinishedEpisodes.key(profile: "p", tracker: "Mal", kitsu: 42)
        let film = FinishedEpisodes.key(profile: "p", tracker: "AniList", kitsu: 7)
        #expect(series == "p|Mal|kitsu:42")
        finished.remember(series, episode: 12)
        finished.remember(film, episode: 1)
        #expect(finished.finishedAt(series) == 12)
        #expect(finished.finishedAt(film) == 1)
        // After a restart: the series is known, the film is not.
        let restarted = FinishedEpisodes(store)
        #expect(restarted.finishedAt(series) == 12)
        #expect(restarted.finishedAt(film) == nil)
        #expect(store.string("animeLists.finished.v1") == #"{"p|Mal|kitsu:42":12}"#)
        restarted.forget(series)
        #expect(restarted.finishedAt(series) == nil)
        #expect(FinishedEpisodes(store).finishedAt(series) == nil)
    }

    @Test func theQueriesAreTheMacs() {
        #expect(AniListQueries.entry.hasPrefix("query ($id: Int) {\n  Media(id: $id, type: ANIME) {\n    id episodes status\n"))
        #expect(AniListQueries.save == "mutation ($mediaId: Int, $progress: Int, $status: MediaListStatus) {\n  SaveMediaListEntry(mediaId: $mediaId, progress: $progress, status: $status) { id progress status }\n}")
        #expect(AniListQueries.saveStatus.hasSuffix("{ id status }\n}"))
        #expect(AniListQueries.saveRewatchDone.contains("status: COMPLETED, repeat: $repeat"))
    }
}

private final class Sent: @unchecked Sendable {
    var values: [Bool] = []
}
