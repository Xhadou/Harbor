import Testing
@testable import HarborKit
@testable import HarborPhone

/// Discover's doors: the top block's columns, then Collections wide beneath. Whatever is missing, no hole.
@MainActor
struct DoorsTests {
    private func doors(_ p: [Place]) -> [[Place]] { DiscoverPage.doors(p) }

    @Test func allFour() { #expect(doors([.movies, .shows, .anime, .collections]) == [[.movies], [.shows, .anime], [.collections]]) }
    @Test func withoutCollections() { #expect(doors([.movies, .shows, .anime]) == [[.movies], [.shows, .anime]]) }
    @Test func withoutMovies() { #expect(doors([.shows, .anime, .collections]) == [[.shows], [.anime], [.collections]]) }
    @Test func withoutShows() { #expect(doors([.movies, .anime, .collections]) == [[.movies], [.anime], [.collections]]) }
    @Test func withoutAnime() { #expect(doors([.movies, .shows, .collections]) == [[.movies], [.shows], [.collections]]) }
    @Test func oneAlone() {
        #expect(doors([.shows]) == [[.shows]])
        #expect(doors([.collections]) == [[.collections]])
        #expect(doors([]).isEmpty)
    }
}
