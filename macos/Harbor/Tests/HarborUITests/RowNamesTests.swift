import Foundation
@testable import HarborKit
import Testing
@testable import HarborUI

/// The headings TMDB's lists come with, in every language the app has.
@Suite struct RowNamesTests {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Strings").standardizedFileURL
    private static let others = Words.languages.map(\.code).filter { $0 != "en" }
    private func words(_ code: String) -> Words { Words(language: code, folder: Self.folder) }

    /// Every heading a genre's page can have, films or shows, is said in every language.
    @Test func aGenresPageHasNoEnglishHeading() {
        let browsing = Browsing(profile: Profile(syncId: "p", name: "Ann", color: "#fff", isPrimary: true), settings: nil, tmdbKey: "k", http: Offline())
        func rows(_ f: TitleFilter, _ kinds: String...) -> [String] { kinds.flatMap { browsing.filterRows(f, $0).map(\.title) } }
        let pages = Genres.movie.flatMap { rows(.genre(id: $0.id, name: $0.name), "movie", "tv") } + Genres.tv.flatMap { rows(.genre(id: $0.id, name: $0.name), "tv") }
            + rows(.studio(id: 1, name: "A"), "movie") + rows(.network(id: 1, name: "A"), "tv") + rows(.runtime(90), "movie") + rows(.year(1999), "movie") + rows(.country(iso: "JP", name: "Japan"), "movie")
        // Whose rows these are stands in front of what they did, which is looked up by itself. "Popular" is Spanish too, and "True Crime" is what German calls it.
        let titles = Set(pages.filter { !$0.contains("'s ") }).subtracting(["Popular", "True Crime"])
        #expect(titles.count > 300)
        let english = /\b(Trending|Recent|Highest|Before|Pre|Best|Hidden|Rated|Currently|From|The)\b/
        for l in Self.others {
            let w = words(l), left = titles.filter { t in let now = RowNames.shown(t, w); return now == t || now.contains("{") || now.contains(english) }
            #expect(left.isEmpty, "\(l): \(left.sorted().prefix(12).map { "\($0) is \(RowNames.shown($0, w))" })")
        }
        let de = words("de")
        #expect(RowNames.shown("90s Comedy", de) == "Aus den 90ern: Komödie")
        #expect(RowNames.shown("Pre-1950 Comedy", de) == "Vor 1950: Komödie")
        #expect(RowNames.shown("Japanese Comedy", de) == "Japan: Komödie")
        // The kinds TMDB has other names for.
        #expect(RowNames.shown("Best of the 50s Science Fiction", de) == "Aus den 50ern: Science-Fiction")
        #expect(RowNames.shown("Korean War & Politics", de) == "Südkorea: Krieg & Politik")
        // One that is in the table stays whole.
        #expect(RowNames.shown("Music Documentaries", de) == de.text("Music Documentaries"))
    }

    /// What the people a genre is known for did: a word may stay as it is, but none is missing.
    @Test func whatPeopleDidIsInTheTables() {
        let told = GenreBook.people.values.flatMap(\.self).map { GenrePerson($0).what }
        for l in Self.others { let w = words(l); #expect(told.filter { w.table[$0] == nil }.isEmpty, "\(l)") }
    }

    @Test func inEnglishTheyStayAsTheyCome() {
        for n in ["Top Rated Comedy Series", "Korean Films", "Comedy + Horror", "90s Horror"] { #expect(RowNames.shown(n, words("en")) == n) }
    }

    /// The pictures' groups have words of their own: "Space" is the key on a keyboard.
    @Test func thePicturesGroupsAreNamedInEveryLanguage() {
        for l in Self.others { let w = words(l); #expect(AvatarCatalogue.groups.filter { w.table[$0.id] == nil }.map(\.id) == [], "\(l)") }
        #expect(AvatarCatalogue.groups.map { words("de").text($0.id) }.contains("Weltall"))
        #expect(words("de").text("Space") == "Abstand")
    }

    private struct Offline: HTTPClient {
        func send(_ request: HTTPRequest) async throws -> HTTPResponse { HTTPResponse(404, "") }
    }
}
