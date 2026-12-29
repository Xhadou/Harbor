import Foundation
import Testing
@testable import HarborKit

private func row(_ award: String, _ year: Int?, _ person: String? = nil, category: String? = nil, work: String? = "Dune", imdb: String? = "tt1160419") -> JSON {
    var o = JSON.Object()
    func put(_ k: String, _ v: String?) { if let v { o[k] = ["value": .string(v)] } }
    put("awardLabel", award); put("date", year.map { "\($0)-01-01T00:00:00Z" }); put("recipientLabel", person); put("categoryLabel", category); put("workLabel", work); put("workImdb", imdb)
    return .object(o)
}
private func answer(_ rows: [JSON]) -> JSON { ["results": ["bindings": .array(rows)]] }

@Suite struct TitleAwardsTests {
    private static let lists = BundledLists(bundled)
    private static let awards = Awards(lists)

    @Test func wikidatasRowsBecomePrizes() {
        let rows = WikidataAwards.rows(answer([
            row("Academy Award for Best Sound", 2022, "Mac Ruth"), row("Academy Award for Best Sound", 2022, "Mark Mangini"), row("Academy Award for Best Sound", 2022, "Mac Ruth"),
            row("Academy Awards", 2022), row("Palme d'Or", nil, work: "http://www.wikidata.org/entity/Q1", imdb: nil), row("Golden Tomato", 2021),
        ]), won: true)
        #expect(rows.map(\.type) == ["oscar", "cannes", "other"])
        #expect(rows[0].category == "Best Sound" && rows[0].year == 2022 && rows[0].people == ["Mac Ruth", "Mark Mangini"] && rows[0].imdb == "tt1160419")
        #expect(rows[1].category == "Palme d'Or" && rows[1].work == nil && rows[1].year == nil)
        #expect(WikidataAwards.kind("British Academy Television Award") == "bafta_tv" && WikidataAwards.kind("British Academy Film Award for Best Film") == "bafta")
    }

    @Test func aPrizeIsCountedOnce() {
        func entry(_ c: String, _ y: Int, _ won: Bool, _ people: [String] = []) -> WikidataAwards.Entry { .init(type: "oscar", name: "Academy Award for \(c)", category: c, year: y, won: won, people: people) }
        let film = WikidataAwards.collapsed([entry("Best Sound", 2021, false, ["A"]), entry("Best Sound", 2022, true), entry("Best Picture", 2021, false)], series: false)
        #expect(film.map(\.won) == [true, false] && film.map(\.year) == [2022, 2022] && film[0].people == ["A"])
        #expect(WikidataAwards.collapsed([entry("Best Drama", 2021, true), entry("Best Drama", 2022, true)], series: true).count == 2)
    }

    @Test func askedOnceAMonthAndBeforeTheAppsOwn() async throws {
        let http = StubHTTP { r in HTTPResponse(status: 200, body: answer(r.url.contains("P1411") ? [row("Academy Award for Best Picture", 2022)] : [row("Academy Award for Best Sound", 2022, "Mac Ruth")]).data) }
        let store = MemoryStore()
        let wikidata = WikidataAwards(http: http, kept: store, clock: { 1000 })
        let got = await Self.awards.of(imdb: "tt1160419", title: "Dune", year: 2021, series: false, wikidata: wikidata)
        // The Oscars as Wikidata has them; the rest, which it didn't name, from the app's file.
        let oscar = try #require(got.first)
        #expect(oscar.id == "oscar" && oscar.wins == 1 && oscar.nominations == 1 && oscar.years == "2022")
        #expect(got.contains { $0.id == "bafta" })
        _ = await wikidata.of(imdb: "tt1160419", series: false)
        #expect(http.sent.count == 2)
        _ = await WikidataAwards(http: http, kept: store, clock: { 1000 + 31 * 24 * 3_600_000 }).of(imdb: "tt1160419", series: false)
        #expect(http.sent.count == 4)
        #expect(await wikidata.of(imdb: "kitsu:1", series: true).isEmpty)
    }

    @Test func anotherFilmOfThatNameHasNone() async {
        let other = await Self.awards.of(imdb: nil, title: "Dune", year: 1950, series: false, wikidata: nil)
        #expect(other.isEmpty)
        let accents = await Self.awards.of(imdb: nil, title: "amelie", year: nil, series: false, wikidata: nil)
        #expect(!accents.isEmpty)
    }

    @Test func theCornerNamesTheMostRenowned() {
        func a(_ t: String, _ wins: Int, _ noms: Int) -> TitleAward {
            TitleAward(prize: Award(type: t, name: t, sub: "", title: t, shorthand: t, label: t, founded: 1, categories: [], filmKeys: [], tint: "#fff", logo: ""),
                       entries: (0..<wins).map { _ in .init(category: "x", year: 2020, won: true, people: []) } + (0..<noms).map { _ in .init(category: "x", year: 2020, won: false, people: []) })
        }
        #expect(TitleAward.forCorner([a("oscar", 0, 3), a("sag", 1, 0), a("annie", 2, 0)]).map(\.id) == ["sag", "annie", "oscar"])
        #expect(TitleAward.forCorner([a("oscar", 1, 3), a("sag", 1, 0), a("annie", 2, 0)]).map(\.id) == ["oscar", "sag"])
        #expect(TitleAward.forCorner([]).isEmpty)
    }

    @Test func whereTheListsHaveIt() async throws {
        let bad = await Self.lists.places(imdb: "tt0903747", series: true)
        #expect(bad.map(\.id) == ["nyt-tv-100"] && bad[0].place == 1 && bad[0].companion?.youtubeId.isEmpty == false)
        #expect(await Self.lists.places(imdb: "tt0903747", series: false).isEmpty)
        // Vertigo: in the poll, the AFI's hundred, and the registry, which doesn't rank.
        let vertigo = await Self.lists.places(imdb: "tt0052357", series: false)
        #expect(vertigo.first?.id == "sight-and-sound-2022" && vertigo.first?.place == 2 && vertigo.last?.place == nil && vertigo.count <= 4)
    }

    @Test func animePrizes() async throws {
        let all = await Self.lists.animeAwards()
        #expect(all.map(\.type) == ["crunchyroll", "taaf", "jmaf", "r_anime", "animation_kobe"])
        for a in all { #expect(await !Self.awards.history(a).isEmpty, "\(a.type)") }
        let kobe = await Self.awards.history(all[4])
        let films = try #require(kobe.first { $0.isFilm })
        #expect(kobe.filter(\.isFilm).count == 1 && films.winners.contains { $0.imdb?.hasPrefix("kitsu:") == true })
        #expect(AwardHistory.filtered(kobe, year: films.winners[0].year, text: "theatrical", naming: true).map(\.id) == [films.id])
        #expect(AwardHistory.filtered(kobe, text: "theatrical").isEmpty)
        let got = await Self.awards.ofAnime(["Kimetsu no Yaiba", "Demon Slayer: Kimetsu no Yaiba Season 2"], year: 2019)
        let first = try #require(got.first)
        #expect(first.id == "crunchyroll" && first.entries[0].category == "Anime of the Year" && first.nominations == 0)
        // One ceremony lists it in English, another in Japanese; the apostrophe is not always the same one.
        let frieren = await Self.awards.ofAnime(["Frieren: Beyond Journey’s End", "Sousou no Frieren"], year: 2023)
        #expect(frieren.map(\.id) == ["crunchyroll", "taaf", "r_anime"] && frieren[0].wins == 4)
        #expect(await Self.awards.ofAnime(["Demon Slayer: Kimetsu no Yaiba"], year: 2040).isEmpty)
        #expect(await Self.awards.ofAnime(["No Such Show"], year: nil).isEmpty)
        #expect(Awards.withoutNumber("Mob Psycho 100") == "Mob Psycho 100" && Awards.withoutNumber("Haikyu!! 2") == "Haikyu!!" && Awards.withoutNumber("Kaiju No. 8") == "Kaiju No. 8")
    }
}

@Suite struct AwardWinningAnimeTests {
    /// The order the current app's own index gives these (anime-awards.ts).
    @Test func winnersByTheYearOfTheirBestWin() async {
        let names = ["Naruto", "Demon Slayer: Kimetsu no Yaiba Season 2", "Frieren: Beyond Journey's End", "Frieren: Beyond Journey's End Season 2", "Your Name.", "Attack on Titan",
                     "Spirited Away", "One Piece", "Mob Psycho 100", "Yuri!!! on ICE", "Solo Leveling", "Death Note", "Cowboy Bebop"]
        let won = await Awards(BundledLists(bundled)).winners(among: names.enumerated().map { Meta(id: "mal:\($0)", type: "series", name: $1) })
        #expect(won.map(\.name) == ["One Piece", "Frieren: Beyond Journey's End", "Solo Leveling", "Demon Slayer: Kimetsu no Yaiba", "Mob Psycho 100", "Your Name", "Yuri!!! on ICE",
                                    "Attack on Titan", "Spirited Away", "Cowboy Bebop"])
        #expect(won[1].id == "mal:2")
    }
}

@Suite struct AnimeDetailsTests {
    private let media: JSON.Object = [
        "title": ["native": "進撃の巨人", "romaji": "Shingeki no Kyojin", "english": "Attack on Titan"], "synonyms": ["AoT", "SnK", " "],
        "nextAiringEpisode": ["airingAt": 1_800_000_000, "episode": 7],
        "stats": ["statusDistribution": [["status": "PLANNING", "amount": 5], ["status": "COMPLETED", "amount": 90], ["status": "DROPPED", "amount": 0]]],
        "relations": ["edges": [
            ["relationType": "SOURCE", "node": ["id": 1, "type": "MANGA", "title": ["english": "Manga"]]],
            ["relationType": "SEQUEL", "node": ["id": 2, "idMal": 25777, "type": "ANIME", "format": "TV", "title": ["english": "Season 2"], "startDate": ["year": 2017], "averageScore": 84]],
            ["relationType": "SIDE_STORY", "node": ["id": 3, "type": "ANIME", "format": "MOVIE", "title": ["romaji": "Movie"]]],
        ]],
        "characters": ["edges": [["role": "MAIN", "node": ["id": 9, "name": ["full": "Eren"], "image": ["large": "https://a/e.png"]]], ["role": "MAIN", "node": ["id": 10, "name": ["full": " "]]]]],
    ]

    @Test func whatAniListSays() {
        let d = AnimeDetails(aniList: media, naming: .english)
        #expect(d.next == .init(episode: 7, at: 1_800_000_000_000) && d.watching.map(\.label) == ["Completed", "Plan to Watch"])
        #expect(d.related.map(\.meta.id) == ["mal:25777", "anilist:3"] && d.related.map(\.relation) == ["Sequel", "Side Story"] && d.related[0].meta.releaseInfo == "2017" && d.related[1].meta.type == "movie")
        #expect(d.characters == [.init(id: "9", name: "Eren", photo: "https://a/e.png", role: "Main")])
        #expect(d.names(besides: "Attack on Titan").map(\.label) == ["Native Title", "Romaji", "Also Known As"])
        #expect(d.names(besides: "Attack on Titan").last?.text == "AoT\u{00A0}\u{00A0}•  SnK")
    }

    @Test func kitsusServices() {
        let s = AnimeDetails.services([
            "data": [["relationships": ["streamer": ["data": ["id": "1"]]], "attributes": ["url": "https://c/x"]], ["relationships": ["streamer": ["data": ["id": "1"]]], "attributes": ["url": "https://c/y"]],
                     ["relationships": ["streamer": ["data": ["id": "2"]]], "attributes": ["url": "javascript:x"]], ["relationships": ["streamer": ["data": ["id": "3"]]], "attributes": ["url": "http://t"]]],
            "included": [["type": "streamers", "id": "1", "attributes": ["siteName": "Crunchyroll"]], ["type": "streamers", "id": "2", "attributes": ["siteName": "Bad"]], ["type": "streamers", "id": "3", "attributes": ["siteName": "Tubi TV"]]],
        ])
        #expect(s.map(\.name) == ["Crunchyroll", "Tubi TV"] && s.map(\.mark) == ["crunchyroll.svg", nil] && s[0].link == "https://c/x")
    }
}
