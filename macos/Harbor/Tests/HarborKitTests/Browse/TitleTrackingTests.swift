import Foundation
import Testing
@testable import HarborKit

struct TitleTrackingTests {
    private static func text(_ r: HTTPRequest) -> String { String(decoding: r.body ?? Data(), as: UTF8.self) }
    private let show = TrackedIds(imdb: "tt1", tmdb: 5, isMovie: false, isAnime: false)
    private let anime = TrackedIds(imdb: "tt9", mal: 25777, aniList: 20958, kitsu: 8671, isMovie: false, isAnime: true)

    private static let simkl: @Sendable (HTTPRequest) -> (Int, String)? = { r in
        if r.url.contains("/sync/activities") { return (200, #"{"all":"2024-01-01T00:00:00Z"}"#) }
        if r.url.contains("/all-items/shows/") { return (200, #"{"shows":[{"status":"hold","show":{"title":"S","ids":{"simkl":1,"imdb":"tt1","tmdb":"5"}}}]}"#) }
        if r.url.contains("/all-items/movies/") { return (200, #"{"movies":[{"status":"completed","movie":{"title":"F","ids":{"simkl":2,"tmdb":"5"}}}]}"#) }
        if r.url.contains("/all-items/anime/") { return (200, #"{"anime":[{"status":"completed","show":{"title":"A","ids":{"simkl":3,"mal":16498,"imdb":"tt9"}}},{"status":"watching","show":{"title":"A 2","ids":{"simkl":4,"mal":25777,"imdb":"tt9"}}}]}"#) }
        return nil
    }

    @Test func aShowStandsWhereSimklHasIt() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.simkl]) { Self.simkl($0) ?? (404, "") }
        let s = await l.standing(show)
        #expect(s.on.keys.sorted { $0.rawValue < $1.rawValue } == [.simkl])
        #expect(s.on[.simkl]?.status == .paused && s.canDrop && !s.marksOnTrakt)
        // A film with the same TMDB number is another title.
        let film = await l.standing(TrackedIds(tmdb: 5, isMovie: true, isAnime: false))
        #expect(film.on[.simkl]?.status == .completed && !film.canDrop)
        #expect(await l.standing(TrackedIds(imdb: "tt404", isMovie: false, isAnime: false)).on[.simkl]?.status == nil)
    }

    /// The seasons of an anime share the show's IMDb id; MyAnimeList's number tells them apart.
    @Test func anAnimeStandsBySeason() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.simkl]) { Self.simkl($0) ?? (404, "") }
        #expect(await l.standing(anime).on[.simkl]?.status == .watching)
        var first = anime; first.mal = 16498
        #expect(await l.standing(first).on[.simkl]?.status == .completed)
        var third = anime; third.mal = 35760
        #expect(await l.standing(third).on[.simkl]?.status == nil)
        var unknown = anime; unknown.mal = nil
        #expect(await l.standing(unknown).on[.simkl]?.status == .watching)
    }

    /// What couldn't be read isn't offered as "not on the list": adding it would overwrite it.
    @Test func aListThatCannotBeReadIsLeftOut() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.mal, .aniList]) { r in
            r.url.contains("graphql") ? (500, "") : (200, #"{"id":25777,"num_episodes":12,"my_list_status":{"status":"on_hold","num_episodes_watched":3}}"#)
        }
        let s = await l.standing(anime)
        #expect(s.on[.aniList] == nil && s.on[.mal]?.status == .paused && s.on[.mal]?.progress == 3 && s.on[.mal]?.total == 12)
        // Neither has what isn't anime.
        #expect(await l.standing(show).on.isEmpty)
    }

    @Test func traktCountsOnlyWhenItHasTheShow() async throws {
        let there: @Sendable (HTTPRequest) -> (Int, String) = { r in
            r.url.contains("/users/hidden/dropped") ? (200, #"[{"show":{"ids":{"imdb":"tt1"}}}]"#) : r.url.contains("watched") ? (500, "") : (200, "[]")
        }
        let (l, _, http) = await TrackerListsTests().lists([.trakt], there)
        #expect(await l.standing(show).canDrop)
        #expect(await !l.standing(TrackedIds(imdb: "tt2", isMovie: false, isAnime: false)).canDrop)
        let before = http.sent.count
        let film = await l.standing(TrackedIds(imdb: "tt1", isMovie: true, isAnime: false))
        #expect(film.marksOnTrakt && !film.canDrop && http.sent.count == before)
    }

    @Test func simklIsToldAndSaysWhatItMadeOfIt() async throws {
        let (l, _, http) = await TrackerListsTests().lists([.simkl]) { r in
            if r.url.contains("add-to-list") { return Self.text(r).contains("tt404") ? (200, #"{"added":{"shows":[]},"not_found":{"shows":[{"ids":{"imdb":"tt404"}}]}}"#) : (201, #"{"added":{"shows":[{"to":"watching"}]},"not_found":{"shows":[]}}"#) }
            if r.url.contains("history/remove") { return (200, "{}") }
            return Self.simkl(r) ?? (404, "")
        }
        let s = await l.standing(anime)
        // It moved the title on by itself.
        #expect(try await l.put(s, on: .simkl, .completed).status == .watching)
        #expect(Self.text(http.sent.last!) == #"{"to":"completed","shows":[{"to":"completed","ids":{"mal":25777}}]}"#)
        try await l.takeOff(s, .simkl)
        #expect(http.sent.last!.url.contains("/sync/history/remove") && Self.text(http.sent.last!) == #"{"shows":[{"ids":{"mal":25777}}]}"#)
        let none = await l.standing(TrackedIds(imdb: "tt404", isMovie: false, isAnime: false))
        await #expect(throws: (any Error).self) { try await l.put(none, on: .simkl, .planned) }
    }

    /// AniList's new entry has a number, without which it couldn't be taken off again.
    @Test func aniListsNewEntryCanBeTakenOff() async throws {
        let (l, _, http) = await TrackerListsTests().lists([.aniList]) { r in
            let b = Self.text(r)
            if b.contains("DeleteMediaListEntry") { return (200, #"{"data":{"DeleteMediaListEntry":{"deleted":true}}}"#) }
            if b.contains("SaveMediaListEntry") { return (200, #"{"data":{"SaveMediaListEntry":{"id":77,"status":"PLANNING","progress":0,"private":false}}}"#) }
            return (200, #"{"data":{"Media":{"episodes":12,"mediaListEntry":null}}}"#)
        }
        var s = await l.standing(anime)
        #expect(s.on[.aniList] != nil && s.on[.aniList]?.status == nil)
        s.on[.aniList] = try await l.put(s, on: .aniList, .planned)
        #expect(s.on[.aniList]?.entry == 77 && s.on[.aniList]?.status == .planned)
        try await l.takeOff(s, .aniList)
        #expect(Self.text(http.sent.last!).contains(#""id":77"#))
    }

    @Test func droppingGoesToEachAndOneRefusingStopsNoOther() async throws {
        let (l, _, http) = await TrackerListsTests().lists([.trakt, .simkl, .mal, .aniList]) { r in
            if r.url.contains("graphql") { return (500, "") }
            if r.method == "PATCH" { return (200, #"{"status":"dropped","num_episodes_watched":3}"#) }
            if r.url.contains("add-to-list") { return (201, #"{"added":{"shows":[{"to":"dropped"}]}}"#) }
            if r.url.contains("hidden/dropped"), r.method == "POST" { return (201, #"{"added":{"shows":1},"not_found":{"shows":[]}}"#) }
            return Self.simkl(r) ?? (200, "[]")
        }
        let s = await l.standing(anime)
        #expect(await l.drop(s) == [DropOutcome(tracker: .aniList, result: .failed), DropOutcome(tracker: .mal, result: .dropped), DropOutcome(tracker: .simkl, result: .dropped), DropOutcome(tracker: .trakt, result: .dropped)])
        #expect(http.sent.contains { $0.url.hasSuffix("/users/hidden/dropped") && Self.text($0) == #"{"shows":[{"ids":{"imdb":"tt9"}}]}"# })
        // No number for it: nothing is sent there, and that is said.
        var bare = TrackedIds(kitsu: 1, isMovie: false, isAnime: true)
        #expect(await l.drop(TitleStanding(ids: bare)).map(\.result) == [.unknown, .unknown, .unknown, .unknown])
        bare = show
        #expect(await l.drop(TitleStanding(ids: bare)).map(\.tracker) == [.simkl, .trakt])
    }

    // MARK: Continue Watching

    @Test func aDroppedShowLeavesNoPlaceBehind() {
        var doc: JSON.Object = [
            "cw": ["items": ["tt1": ["t": 5, "v": ["id": "tt1", "type": "series", "positionMs": 9000, "durationMs": 90000, "t": 5]], "tt12": ["t": 5, "v": ["id": "tt12", "type": "series", "positionMs": 9000, "durationMs": 90000, "t": 5]]]],
            "resume": ["items": ["tt1|s1e2": ["t": 5, "v": ["ms": 9000]], "tt12|s1e1": ["t": 5, "v": ["ms": 9000]]]],
        ]
        editDropped(&doc, ids: ["tt1", "kitsu:4"], t: 10)
        #expect(privatePlacesOf(.object(doc)).map(\.id) == ["tt12"])
        #expect(doc["resume"]?["items"]?.object?.keys.sorted() == ["tt12|s1e1"])
        #expect(doc["cw"]?["gone"]?["tt1"]?.looseInt == 10 && doc["cw"]?["gone"]?["kitsu:4"] == nil)
        #expect(doc["dismissed"]?["items"]?.object?.count == 2)
    }

    // MARK: When it comes out

    private func film(_ results: String, date: String = "2026-12-30") -> ReleaseDates {
        ReleaseDates(try! JSON(parsing: #"{"release_date":"\#(date)","status":"Released","release_dates":{"results":\#(results)}}"#).object!, kind: "movie", region: "in")
    }

    @Test func aFilmsDaysAreThoseOfTheViewersCountry() {
        let d = film(#"[{"iso_3166_1":"US","release_dates":[{"type":3,"release_date":"2026-12-20T00:00:00.000Z"},{"type":4,"release_date":"2027-02-01T00:00:00.000Z"},{"type":4,"release_date":"2027-01-15T00:00:00.000Z"}]},{"iso_3166_1":"IN","release_dates":[{"type":2,"release_date":"2026-12-24T00:00:00.000Z"},{"type":3,"release_date":"2026-12-26T00:00:00.000Z"},{"type":1,"release_date":"2026-12-01T00:00:00.000Z"},{"type":3,"release_date":"nonsense"}]}]"#)
        #expect(d.releases == [.init(kind: .cinema, date: "2026-12-24", country: "IN"), .init(kind: .digital, date: "2027-01-15", country: "US")])
        #expect(d.ahead(today: "2027-01-14").count == 2 && d.ahead(today: "2027-01-15").isEmpty)
        #expect(d.isUpcoming(today: "2026-12-29") && !d.isUpcoming(today: "2026-12-30"))
    }

    @Test func daysAreCountedOnTheCalendar() {
        #expect(ReleaseDates.days(to: "2026-12-24", today: "2026-12-23") == 1)
        // Across the change to summer time, and over a leap day.
        #expect(ReleaseDates.days(to: "2027-04-01", today: "2027-03-01") == 31 && ReleaseDates.days(to: "2028-03-01", today: "2028-02-28") == 2)
        #expect(ReleaseDates.days(to: "2027-02-30", today: "2027-02-01") == nil && ReleaseDates.days(to: nil, today: "2027-02-01") == nil)
        #expect(ReleaseDates.isUpcoming(year: "2027–", today: "2026-12-23") && !ReleaseDates.isUpcoming(year: "2026", today: "2026-12-23"))
        let planned = ReleaseDates(["status": "Planned"], kind: "tv", region: "US"), ended = ReleaseDates(["status": "Ended"], kind: "tv", region: "US")
        #expect(planned.isUpcoming(today: "2026-12-23") && !ended.isUpcoming(today: "2026-12-23"))
    }
}
