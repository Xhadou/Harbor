import Foundation
import Testing
@testable import HarborKit

/// What stands for a kind of title.
struct KindFacesTests {
    @Test func theBestKnownOfAKindTheTrueOnesFirst() async throws {
        let http = web { q in
            guard q.path == "discover/movie", q.query["sort_by"] == "vote_count.desc" else { return nil }
            switch (q.query["with_genres"], q.query["with_original_language"], q.query["primary_release_date.gte"]) {
            case ("27", nil, nil): return results([film(1, "Funny Ghosts", ["genre_ids": [35, 27]]), film(2, "The Ghost", ["genre_ids": [27, 35]])])
            case (nil, "hi", nil): return results([film(3, "Hindi")])
            case (nil, "ta|te", nil): return results([film(4, "Tamil")])
            case (nil, nil, "1990-01-01"): return q.query["primary_release_date.lte"] == "1999-12-31" ? results([film(5, "Nineties")]) : nil
            default: return nil
            }
        }
        let b = browsing(http)
        #expect(try await b.known(for: .genre("Horror")).map(\.name) == ["The Ghost", "Funny Ghosts"])
        #expect(try await b.known(for: .languages("hi")).map(\.name) == ["Hindi"])
        #expect(try await b.known(for: .languages("ta|te")).map(\.name) == ["Tamil"])
        #expect(try await b.known(for: .decade(1990)).map(\.name) == ["Nineties"])
        #expect(try await b.known(for: .blackAndWhite).isEmpty == false)
    }

    /// Where films are held a kind stands for its shows, and where anime is, for nothing Japanese and drawn.
    @Test func showsAndNoAnimeWhereThatIsAsked() async throws {
        let http = web { q in
            guard q.path == "discover/tv" else { return nil }
            switch (q.query["with_genres"], q.query["first_air_date.gte"]) {
            case ("10759", nil): return results([show(1, "Drawn", ["genre_ids": [16, 10759], "original_language": "ja"]), show(2, "Fights", ["genre_ids": [10759]])])
            case (nil, "1990-01-01"): return q.query["first_air_date.lte"] == "1999-12-31" ? results([show(3, "Nineties")]) : nil
            default: return nil
            }
        }
        let b = browsing(http)
        #expect(try await b.known(for: .genre("Action"), as: "tv").map(\.name) == ["Fights", "Drawn"])
        #expect(try await b.withoutAnime.known(for: .genre("Action"), as: "tv").map(\.name) == ["Fights"])
        #expect(try await b.withoutAnime.grid(TitleWish(kinds: ["tv"], genre: "Action")).more().items.map(\.name) == ["Fights"])
        #expect(try await b.known(for: .decade(1990), as: "tv").map(\.name) == ["Nineties"])
        #expect(try await b.known(for: .genre("Horror"), as: "tv").isEmpty)
        #expect(try await b.known(for: .blackAndWhite, as: "tv").isEmpty)
    }

    /// A child's shelves have titles of their own; nothing is asked for it.
    @Test func aChildGetsNone() async throws {
        let b = browsing(web { _ in results([film(1)]) }, profile: child(7))
        for k in [TitleKind.genre("Horror"), .languages("hi"), .decade(1990), .anime, .blackAndWhite] { #expect(try await b.known(for: k).isEmpty) }
    }

    @Test func withoutAKeyAGenreIsCinemetas() async throws {
        let http = web { q in
            guard q.host == "v3-cinemeta.strem.io" else { return nil }
            return ["metas": [["id": "tt1", "type": "movie", "name": "One", "poster": "p", "genres": ["Horror"]]]]
        }
        let b = browsing(http, key: nil)
        #expect(try await b.known(for: .genre("Horror")).map(\.name) == ["One"])
        #expect(try await b.known(for: .languages("hi")).isEmpty)
        #expect(try await b.known(for: .decade(1990)).isEmpty)
    }
}
