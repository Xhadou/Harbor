import Foundation
import Testing
@testable import HarborKit

@Suite struct AroundListsTests {
    private func cast(_ id: Int, _ name: String, _ order: Int) -> JSON { .object(["id": JSON(id), "name": .string(name), "order": JSON(order), "profile_path": "/f.jpg"]) }
    private func crew(_ id: Int, _ name: String, _ job: String) -> JSON { .object(["id": JSON(id), "name": .string(name), "job": .string(job)]) }

    private func studio() -> StubHTTP {
        web { a in
            if a.path == "company/9" {
                return .object(["name": "Lantern", "origin_country": "GB", "headquarters": "London", "homepage": "", "parent_company": .object(["id": 4, "name": "Big House"])])
            }
            if a.path == "discover/movie" {
                guard a.query["with_companies"] == "9" else { return nil }
                return switch a.query["sort_by"] {
                case "popularity.desc": results([film(1), film(2), film(3)])
                case "revenue.desc": results([film(3), film(2)])
                case "primary_release_date.asc": results([film(7), film(1)])
                default: nil
                }
            }
            guard a.path.hasPrefix("movie/"), let n = Int(a.path.dropFirst(6)), a.query["append_to_response"] == "credits,external_ids" else { return nil }
            let made = [1: 0, 2: 500_000_000, 3: 1_250_000_000, 7: 0][n] ?? 0
            var o: JSON.Object = [
                "id": JSON(n), "imdb_id": .string("tt\(n)"), "release_date": .string(n == 7 ? "1974-02-01" : "2010-01-01"), "revenue": JSON(made), "vote_count": JSON(n == 2 ? 900 : 400),
                "vote_average": JSON(n == 2 ? 8.24 : 9), "genres": .array([.object(["id": 28, "name": "Action"]), .object(["id": n == 7 ? 18 : 35, "name": "x"])]),
                "credits": .object([
                    "cast": .array([self.cast(100, "Ada", 0), self.cast(100 + n, "Once \(n)", 1), self.cast(200 + n, "Other \(n)", 2)] + (n < 3 ? [self.cast(300, "Bo", 5)] : [])),
                    "crew": .array([self.crew(50, "Cy", "Director"), self.crew(51, "Writer", "Writer")]),
                ]),
            ]
            if n < 4 { o["belongs_to_collection"] = .object(["id": JSON(n == 1 ? 70 : 71), "name": .string("Saga \(n == 1 ? 70 : 71)")]) }
            return .object(o)
        }
    }

    @Test func aStudiosFacts() async throws {
        let b = browsing(studio()), filter = TitleFilter.studio(id: 9, name: "Lantern")
        let d = try #require(await b.details(of: filter))
        #expect(d.country == "GB" && d.headquarters == "London" && d.homepage == nil)
        #expect(d.parent == .studio(id: 4, name: "Big House"))

        let f = try #require(await b.facts(of: filter, kind: "movie"))
        #expect(f.titles.map(\.number) == [1, 2, 3, 7])
        #expect(f.first?.number == 7 && f.first?.year == 1974)
        #expect(f.grossing.map(\.number) == [3, 2] && f.gross == 1_750_000_000)
        #expect(f.acclaimed?.number == 2 && f.acclaimed?.rating == 8.2)
        #expect(f.genres == ["Action", "Comedy"] || f.genres == ["Action", "Comedy", "Drama"])
        #expect(f.sagas.map(\.id) == [71, 70])
        #expect(f.faces.map(\.name) == ["Ada", "Bo"])
        #expect(f.makers.map(\.name) == ["Cy"] && f.makers[0].titles == 4 && f.makers[0].job == "Director")
        #expect(f.longest.isEmpty)
        #expect(f.decades(now: 2026) == [1970, 1980, 1990, 2000, 2010, 2020])
    }

    @Test func aNetworksFacts() async throws {
        let http = web { a in
            if a.path == "discover/tv" { return a.query["sort_by"] == "revenue.desc" ? nil : results([show(1), show(2), show(3)]) }
            guard a.path.hasPrefix("tv/"), let n = Int(a.path.dropFirst(3)), a.query["append_to_response"]?.hasPrefix("aggregate_credits") == true else { return nil }
            return .object(["id": JSON(n), "first_air_date": "2021-01-01", "number_of_episodes": JSON(n * 10), "number_of_seasons": JSON(n), "status": .string(n == 1 ? "Ended" : "Returning Series"),
                            "aggregate_credits": .object(["crew": .array([.object(["id": 5, "name": "Wren", "jobs": .array([.object(["job": "Writer"])])])])])])
        }
        let f = try #require(await browsing(http).facts(of: .network(id: 1, name: "One"), kind: "tv"))
        #expect(f.longest.map(\.episodes) == [30, 20, 10] && f.onAir == 2 && f.grossing.isEmpty)
        #expect(f.makers.map(\.job) == ["Writer"])
        // One decade is no journey through them.
        #expect(f.decades(now: 2026).isEmpty)
    }

    @Test func nothingForAChildOrWithoutAKey() async {
        let f = TitleFilter.studio(id: 9, name: "Lantern")
        #expect(await browsing(studio(), profile: child(8)).facts(of: f, kind: "movie") == nil)
        #expect(await browsing(studio(), profile: child(8)).details(of: f) == nil)
        #expect(await browsing(studio(), key: nil).facts(of: f, kind: "movie") == nil)
        #expect(await browsing(studio()).facts(of: .year(1999), kind: "movie") == nil)
    }

    @Test func aCountrysCanon() async {
        @Sendable func row(_ id: String, _ name: String, _ year: String) -> JSON { .object(["imdb": .object(["value": .string(id)]), "wl": .object(["value": .string(name)]), "year": .object(["value": .string(year)])]) }
        let many = (1...9).map { row("tt\($0)", "Film \($0)", "19\(50 + $0)") }
        let http = web { a in
            guard a.host == "query.wikidata.org", let q = a.query["query"] else { return nil }
            #expect(q.contains("wd:Q142 ;") && q.contains("wd:Q11424"))
            return .object(["results": .object(["bindings": .array(many + [row("tt1", "Again", "1951"), row("nm5", "No film", "1951")])])])
        }
        let all = await browsing(http).canon(of: "fr", kind: "movie")
        #expect(all.map(\.id) == (1...9).map { "tt\($0)" } && all[0].releaseInfo == "1951" && all[0].type == "movie")
        #expect(await browsing(http).canon(of: "ZZ", kind: "movie").isEmpty)
        #expect(Browsing.canonQuery("Q17", "tv").contains("wdt:P279* wd:Q5398426"))
    }

    // MARK: - Genres

    private func credit(_ id: Int, _ more: JSON.Object) -> JSON { film(id, nil, (["media_type": "movie", "vote_count": 1000] as JSON.Object).merging(more)) }

    @Test func whatSomeoneDidInAGenre() throws {
        let p = try #require(GenrePerson.inRow("spotlight-Clint Eastwood", of: "Western"))
        #expect(p.craft == .actor && GenrePerson.inRow("spotlight-Clint Eastwood", of: "War")?.craft == .director)
        let o = BrowseOptions()
        let cast = [
            credit(1, ["character": "Blondie", "genre_ids": [37], "vote_average": 8.8]), credit(2, ["character": "Self", "genre_ids": [37]]),
            credit(3, ["character": "Harry", "genre_ids": [80]]), credit(4, ["character": "Man (uncredited)", "genre_ids": [37]]), credit(1, ["character": "Again", "genre_ids": [37]]),
            credit(5, ["character": "Munny", "genre_ids": [37], "vote_average": 2]),
        ].compactMap { PersonCredit($0, options: o) }
        #expect(p.best(cast: cast, crew: [], genre: 37).map(\.number) == [1, 5])
    }

    @Test func aGenresPeopleChangeByTheDay() {
        let http = web { _ in nil }
        let today = browsing(http).peopleRows("Action", id: 28).map(\.title)
        #expect(today.count == 6 && Set(today).count == 6)
        #expect(today == browsing(http).peopleRows("Action", id: 28).map(\.title))
        let days = (1...5).map { browsing(http, clock: clock("2026-12-0\($0)T12:00:00Z")).peopleRows("Action", id: 28).map(\.title) }
        #expect(Set(days).count > 1)
        #expect(browsing(http).peopleRows("Nothing", id: 1).isEmpty)
        for (genre, people) in GenreBook.people { for l in people { let p = GenrePerson(l); #expect(!p.name.isEmpty && !p.what.isEmpty && GenrePerson.inRow("spotlight-\(p.name)", of: genre) == p) } }
    }

    @Test func aSubjectAsksByItsKeywords() async throws {
        let http = web { a in
            if a.path == "search/keyword" { return a.query["query"] == "italian western" ? results([.object(["id": 12, "name": "Italian Western"])]) : results([.object(["id": 3, "name": "other"]), .object(["id": 11, "name": "spaghetti western"])]) }
            return a.path == "discover/movie" && a.query["with_keywords"] == "11|12" ? results([film(1)]) : nil
        }
        let row = try #require(browsing(http).topicRows("Western", kind: "movie").first)
        #expect(row.title == "Spaghetti Westerns")
        #expect(try await row.fetch(1).map(\.id) == ["tmdb:movie:1"])
    }
}
