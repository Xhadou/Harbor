import Testing
@testable import HarborKit

@Suite struct TitleFactsTests {
    private func facts(_ more: JSON.Object, kind: String = "movie", region: String = "IN") -> TitleFacts { TitleFacts(more, kind: kind, region: region) }

    @Test func aFilmsMakersAreGroupedByJob() {
        let f = facts(["credits": ["crew": [
            ["id": 1, "name": "Ann", "job": "Director"], ["id": 1, "name": "Ann", "job": "Screenplay"], ["id": 2, "name": "Bo", "job": "Novel"], ["id": 1, "name": "Ann", "job": "Writer"],
            ["id": 3, "name": "Cy", "job": "Executive Producer"], ["name": "Di", "job": "Original Music Composer"], ["id": 5, "name": "Ed", "job": "Editor"], ["id": 6, "name": "Flo", "job": "Editor"], ["id": 7, "job": "Gaffer"],
        ]]])
        #expect(f.credits.map(\.label) == ["Director", "Writers", "Producers", "Music", "Editors"])
        #expect(f.credits[1].people.map(\.name) == ["Ann", "Bo"] && f.credits[3].people == [.init(number: 0, name: "Di")])
        // Nobody to lead them: no credits at all.
        #expect(facts(["credits": ["crew": [["id": 3, "name": "Cy", "job": "Producer"]]]]).credits.isEmpty)
    }

    @Test func theCrewComeWithTheirPhotos() {
        let f = facts(["created_by": [["id": 9, "name": "Max", "profile_path": "/max.jpg"]], "credits": ["crew": [["id": 1, "name": "Ann", "job": "Director", "profile_path": "/ann.jpg"], ["id": 2, "name": "Bo", "job": "Editor"]]]], kind: "tv")
        #expect(f.credits.map { $0.people.map(\.photo) } == [[tmdbImage("/ann.jpg", "w185")], [tmdbImage("/max.jpg", "w185")], [nil]])
    }

    @Test func aShowsCrewHasSeveralJobsEach() {
        let f = facts(["created_by": [["id": 9, "name": "Max"]], "aggregate_credits": ["crew": [["id": 2, "name": "Bo", "jobs": [["job": "Producer"], ["job": "Teleplay"]]]]], "credits": ["crew": [["id": 1, "name": "Ann", "job": "Director"]]]], kind: "tv")
        #expect(f.credits.map(\.label) == ["Creator", "Writer", "Producers"])
    }

    @Test func informationInItsOrder() {
        let film = facts([
            "title": "Amélie", "original_title": "Le Fabuleux Destin", "status": "Released", "budget": 10_000_000, "revenue": 1_845_000_000, "vote_average": 7.91, "vote_count": 1234,
            "genres": [["id": 35, "name": "Comedy"]], "production_companies": [["id": 1, "name": "A"], ["id": 2, "name": "B"], ["id": 3, "name": "C"], ["id": 4, "name": "D"]],
            "production_countries": [["iso_3166_1": "FR", "name": "France"]], "spoken_languages": [["iso_639_1": "fr", "english_name": "French", "name": "Français"], ["iso_639_1": "ru", "name": "R"]],
        ])
        #expect(film.lines.map(\.label) == ["Status", "Studio", "Country", "Original language", "Original title", "Genres", "Budget", "Revenue", "Rating"])
        #expect(film.lines[1].value == .links([.init(name: "A", opens: .studio(id: 1, name: "A")), .init(name: "B", opens: .studio(id: 2, name: "B")), .init(name: "C", opens: .studio(id: 3, name: "C"))]))
        #expect(film.lines[3].value == .links([.init(name: "French", opens: .language(iso: "fr", name: "French"))]))
        #expect(film.lines[6].value == .text("$10M") && film.lines[7].value == .text("$1.8B") && film.lines[8].value == .votes("7.9", count: 1234))
        let show = facts(["name": "X", "original_name": "X", "number_of_seasons": 2, "number_of_episodes": 19, "first_air_date": "2022-02-18", "networks": [["id": 2552, "name": "Apple TV+"]], "budget": 0], kind: "tv")
        #expect(show.lines.map(\.label) == ["Seasons", "First aired", "Networks"] && show.lines[0].value == .seasons(2, episodes: 19))
        #expect(TitleFacts.dollars(750_400) == "$750K")
    }

    /// TMDB lists the languages spoken in it in its own order: the first of them needn't be the one it was made in.
    @Test func theOriginalLanguageIsNotTheFirstOneSpoken() {
        func language(_ raw: JSON.Object) -> TitleFacts.Line.Value? { facts(raw).lines.first { $0.label == "Original language" }?.value }
        let spoken: JSON = [["iso_639_1": "nl", "english_name": "Dutch"], ["iso_639_1": "en", "english_name": "English"]]
        #expect(language(["original_language": "en", "spoken_languages": spoken]) == .links([.init(name: "English", opens: .language(iso: "en", name: "English"))]))
        // Not among those spoken: still that one.
        #expect(language(["original_language": "ja", "spoken_languages": spoken]) == .links([.init(name: "Japanese", opens: .language(iso: "ja", name: "Japanese"))]))
    }

    @Test func whereItStreams() {
        let raw: JSON.Object = ["watch/providers": ["results": [
            "IN": ["link": "https://t/in", "flatrate": [["provider_id": 8, "provider_name": "Netflix", "logo_path": "/n.jpg", "display_priority": 5], ["provider_id": 9, "provider_name": "No logo"]],
                   "ads": [["provider_id": 8, "provider_name": "Netflix", "logo_path": "/n.jpg"], ["provider_id": 3, "provider_name": "Free", "logo_path": "/f.jpg", "display_priority": 1]], "rent": [["provider_id": 4, "provider_name": "Rent", "logo_path": "/r.jpg"]]],
            "US": ["flatrate": [["provider_id": 1, "provider_name": "US", "logo_path": "/u.jpg"]]],
        ]]]
        #expect(facts(raw).services == [.init(id: 3, name: "Free", logo: "https://image.tmdb.org/t/p/w92/f.jpg", link: "https://t/in"), .init(id: 8, name: "Netflix", logo: "https://image.tmdb.org/t/p/w92/n.jpg", link: "https://t/in")])
        #expect(facts(raw, region: "fr").services.map(\.name) == ["US"] && facts([:]).services.isEmpty)
    }
}
