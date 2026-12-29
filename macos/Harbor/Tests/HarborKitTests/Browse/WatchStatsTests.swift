import Foundation
@testable import HarborKit
import Testing

@Suite struct WatchStatsTests {
    private let clock = BrowseClock(now: { ms("2026-12-23T12:00:00Z") }, zone: TimeZone(identifier: "UTC")!)
    private static func ms(_ s: String) -> Int { ISODate.instantMs(s)! }
    private func ev(_ id: String, _ kind: WatchEvent.Kind, _ day: String) -> WatchEvent { WatchEvent(id: id, title: id.uppercased(), kind: kind, at: Self.ms(day + "T20:00:00Z")) }

    @Test func addsUpThisYear() throws {
        let s = try #require(WatchStats.of([ev("a", .movie, "2026-03-01"), ev("b", .series, "2026-02-01"), ev("b", .series, "2026-02-01"), ev("c", .anime, "2026-05-02"), ev("old", .movie, "2025-05-02")], clock: clock))
        #expect(s.year == 2026 && s.titles == 3 && s.plays == 4)
        #expect(s.movies == 1 && s.series == 2 && s.anime == 1)
        #expect(s.hours == 4) // 115 + 3 × 42 minutes
        #expect(s.top.map(\.id) == ["b", "a", "c"] && s.top[0].count == 2)
        #expect(s.first?.id == "b")
        #expect(s.longest == ("2026-02-01", 2))
        #expect(s.viewer == .balanced)
    }

    @Test func aYearWithNothingShowsEverything() {
        let s = WatchStats.of([ev("old", .movie, "2024-05-02")], clock: clock)
        #expect(s?.year == nil && s?.plays == 1)
        #expect(WatchStats.of([], clock: clock) == nil)
    }

    @Test func namesTheViewer() {
        func viewer(_ e: [WatchEvent]) -> WatchStats.Viewer? { WatchStats.of(e, clock: clock)?.viewer }
        #expect(viewer([ev("a", .anime, "2026-01-01"), ev("b", .movie, "2026-01-02")]) == .anime)
        #expect(viewer((0..<8).map { ev("s\($0)", .series, "2026-01-01") }) == .binger)
        #expect(viewer([ev("a", .movie, "2026-01-01")]) == .films)
        #expect(viewer([ev("a", .series, "2026-01-01")]) == .series)
        let wide = (0..<60).map { i in ev("t\(i)", i % 2 == 0 ? .movie : .series, "2026-0\(1 + i % 9)-1\(i % 7)") }
        #expect(viewer(wide) == .explorer)
    }

    @Test func theYearInWeeksEndsToday() throws {
        let w = try #require(WatchStats.of([ev("a", .movie, "2026-12-23"), ev("a", .movie, "2025-12-25")], clock: clock)).weeks(clock)
        #expect(w.count == 52 && w.allSatisfy { $0.count == 7 })
        #expect(w.last?.last?.day == "2026-12-23" && w.last?.last?.count == 1)
        #expect(w.first?.first?.day == "2025-12-25")
    }

    @Test func marksKeepTheirTimes() {
        let doc: JSON = ["episodes": ["items": ["tt1|1|2": ["t": 500], "tt1|1|3": ["t": 500], "kitsu:9|1|1": ["t": 700], "bad": ["t": 1]]],
                         "watchedAt": ["items": ["tt1|1|3": ["t": 500, "v": 900]]],
                         "movies": ["items": ["tt5": ["t": 800]]],
                         "meta": ["items": ["tt1": ["t": 1, "v": ["name": "Show"]]]]]
        let m = watchedMarksOf(doc).sorted { $0.at < $1.at }
        #expect(m.map(\.at) == [500, 700, 800, 900])
        #expect(m[0].id == "tt1" && m[0].name == "Show" && m[0].episode == SeasonEpisode(season: 1, episode: 2))
        #expect(m[2].episode == nil)
    }

    @Test func aTitleWithMarksIsCountedByThem() {
        func entry(_ id: String, _ type: String, _ at: Int) -> LibraryEntry { LibraryEntry(LibItem(id: id, name: id, type: type, poster: nil, mtime: "", state: nil), date: at, point: nil) }
        let marks = [WatchedMark(id: "tt1", name: nil, episode: SeasonEpisode(season: 1, episode: 1), at: 10), WatchedMark(id: "tt1", name: nil, episode: SeasonEpisode(season: 1, episode: 2), at: 20),
                     // A season marked at once, and a title nobody knows the name of.
                     WatchedMark(id: "tt1", name: nil, episode: SeasonEpisode(season: 2, episode: 1), at: 30), WatchedMark(id: "tt1", name: nil, episode: SeasonEpisode(season: 2, episode: 2), at: 30),
                     WatchedMark(id: "tt7", name: nil, episode: nil, at: 40)]
        let e = WatchEvent.local(history: [entry("tt1", "series", 30), entry("tt2", "movie", 50), entry("kitsu:3", "series", 60)], marks: marks)
        #expect(e.map(\.id) == ["tt1", "tt1", "tt1", "tt2", "kitsu:3"])
        #expect(e.map(\.kind) == [.series, .series, .series, .movie, .anime])
    }

    @Test func genresAreWeighedAndPeopleSeenTwice() {
        func t(_ id: String, _ n: Int) -> WatchStats.Title { .init(id: id, name: id, kind: .series, count: n) }
        let f = WatchStats.faces([(t("a", 5), Meta(genres: ["Drama"], cast: ["Ann", " Bo "])), (t("b", 1), Meta(genres: ["Comedy", "Drama"], cast: ["Ann", "Cy"]))])
        #expect(f.genres.map(\.name) == ["Drama", "Comedy"] && f.genres.map(\.count) == [6, 1])
        #expect(f.people == [.init(name: "Ann", count: 2)])
    }
}
