import Testing
@testable import HarborKit

/// The episode a show's page opens on.
struct OpeningEpisodeTests {
    private let now = isoMs("2026-12-22T00:00:00.000Z")
    private let hour = 3_600_000
    private func ep(_ s: Int, _ e: Int, _ released: String? = "2020-01-01T00:00:00.000Z", show: String = "tt1") -> Video {
        Video(id: "\(show):\(s):\(e)", season: s, episode: e, released: released)
    }
    private var show: [Video] { (1...3).map { ep(1, $0) } + (1...3).map { ep(2, $0) } }
    private func at(_ video: String, _ share: Double, id: String = "tt1", flagged: Int = 0) -> LibItem {
        LibItem(id: id, name: "Show", type: "series", state: LibState(timeOffset: Int(kotlin: Double(hour) * share), duration: hour, videoId: video, flaggedWatched: flagged))
    }

    private func open(_ watched: Set<String> = [], asked: String? = nil, pointed: SeasonEpisode? = nil, place: LibItem? = nil, last: LibItem?? = .none, list: [Video]? = nil) -> String? {
        let l = last ?? place
        return openingEpisode(list ?? show, watched: watched, asked: asked, pointed: pointed, place: place, last: l, now: now)
            .map { "\($0.episode.key)\($0.resume ? " resume" : "")" }
    }

    @Test func aNewShowOpensAtItsStart() { #expect(open() == "1:1") }

    @Test func theOnePartWayIsCarriedOnWith() {
        #expect(open(["1:1"], place: at("tt1:2:1", 0.4)) == "2:1 resume")
        // Ticked at 70% already, but still part-way: Continue Watching holds it, so does the page.
        #expect(open(["1:1", "1:2"], place: at("tt1:1:2", 0.8)) == "1:2 resume")
    }

    @Test func afterAFinishedEpisodeComesTheNextUnwatched() {
        #expect(open(["1:1", "1:2"], last: at("tt1:1:2", 0.0)) == "1:3")
        // Across the season's end, and past ones seen already.
        #expect(open(["1:3", "2:1"], last: at("tt1:1:3", 0.0)) == "2:2")
    }

    @Test func anEpisodeStoppedShortIsNotPassedOver() { #expect(open(["1:1"], last: at("tt1:1:2", 0.0)) == "1:2") }

    @Test func withNothingLeftAheadTheFirstMissedOneIsNext() {
        #expect(open(["1:1", "1:3", "2:1", "2:2", "2:3"], last: at("tt1:2:3", 0.0)) == "1:2")
    }

    @Test func ticksWithoutALastPlaceStillCount() { #expect(open(["1:1", "1:2"]) == "1:3") }

    @Test func episodesNotOutYetWait() {
        let airing = show + [ep(2, 4, "2026-12-29T00:00:00.000Z"), ep(2, 5, "2027-01-05")]
        let seen = Set(show.map(\.key))
        #expect(open(seen, last: at("tt1:2:3", 0.0), list: airing) == "2:3")
        #expect(open(seen, list: airing) == "1:1")
        // One without a date is taken to be out.
        #expect(open(seen, last: at("tt1:2:3", 0.0), list: show + [ep(2, 4, nil)]) == "2:4")
    }

    @Test func theOneAskedForWins() {
        #expect(open(asked: "tt1:2:1", place: at("tt1:1:2", 0.4)) == "2:1")
        #expect(open(asked: "tt1:1:2", place: at("tt1:1:2", 0.4)) == "1:2 resume")
        // Watched since the page was opened for it: on to the next.
        #expect(open(["2:1"], asked: "tt1:2:1", last: at("tt1:2:1", 0.0)) == "2:2")
    }

    @Test func theOnePointedAtIsOpenedSeenOrNot() {
        #expect(open(["1:1", "1:2"], pointed: SeasonEpisode(season: 1, episode: 1), last: at("tt1:1:2", 0.0)) == "1:1")
        #expect(open(["1:1"], pointed: SeasonEpisode(season: 1, episode: 2), place: at("tt1:1:2", 0.4)) == "1:2 resume")
        // One the show hasn't got: as without it.
        #expect(open(["1:1"], pointed: SeasonEpisode(season: 9, episode: 1)) == "1:2")
    }

    @Test func animeWithoutCloudTicksGoesOnToo() {
        let anime = (1...3).map { n -> Video in var v = ep(1, n, show: "kitsu:5"); v.id = "kitsu:5:\(n)"; return v }
        #expect(open(last: at("kitsu:5:2", 0.0, id: "kitsu:5", flagged: 1), list: anime) == "1:3")
        #expect(open(last: at("kitsu:5:2", 0.0, id: "kitsu:5"), list: anime) == "1:2")
    }

    @Test func aPlaceUnderAnotherCatalogsIdIsTheSameEpisode() {
        #expect(open(place: at("tmdb:9:1:2", 0.4, id: "tmdb:9")) == "1:2 resume")
    }

    @Test func noEpisodesNoOpening() { #expect(open(list: []) == nil) }

    @Test func aSeasonIsEnteredWhereItIsUnwatched() {
        let all = show
        let second = all.filter { $0.season == 2 }
        #expect(landingIn(second, start: all[4], watched: [], now: now) == 1)
        #expect(landingIn(second, start: all[0], watched: ["2:1"], now: now) == 1)
        #expect(landingIn(second, start: all[0], watched: ["2:1", "2:2", "2:3"], now: now) == 0)
    }

    @Test func aDateWithoutATimeCountsAsThatDayInUTC() {
        let list = [ep(1, 1), ep(1, 2, "2026-12-22"), ep(1, 3, "2026-12-23")]
        #expect(open(["1:1"], list: list) == "1:2")
        #expect(open(["1:1", "1:2"], list: list) == "1:1")
    }

    @Test func aPlaceIsOnlyForItsOwnEpisodeAndNotAFinishedOne() {
        func left(_ at: Int, video: String?, ask: String, film: Bool = false, point: Double? = nil) -> Int? {
            LibItem(id: "tt1", state: LibState(timeOffset: at, duration: 100_000, videoId: video)).leftAt(ask, film: film, point: point)
        }
        #expect(left(40_000, video: "tt1:1:2", ask: "tt1:1:2") == 40_000)
        #expect(left(40_000, video: "tt1:1:2", ask: "tt1:1:3") == nil)
        #expect(left(40_000, video: "tt1", ask: "tmdb:movie:9", film: true) == 40_000)
        #expect(left(4_000, video: nil, ask: "tt1:1:2") == nil)
        #expect(left(96_000, video: "tt1:1:2", ask: "tt1:1:2") == nil)
        #expect(left(80_000, video: "tt1:1:2", ask: "tt1:1:2", point: 0.75) == nil)
        #expect(LibItem(id: "tt1").leftAt("tt1", film: true) == nil)
    }
}
