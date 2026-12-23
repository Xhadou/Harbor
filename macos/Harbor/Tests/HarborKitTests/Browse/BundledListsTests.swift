import Foundation
import Testing
@testable import HarborKit

/// The released app's own files, where build-app.sh takes them from.
private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../..").standardizedFileURL
private let places = ["macos/Harbor/Lists", "src/data/curated", "src/data/film-registry", "src/data", "src/lib/providers/tmdb"]
let bundled = BundledFiles { name in places.lazy.compactMap { try? Data(contentsOf: repo.appendingPathComponent("\($0)/\(name)")) }.first }

@Suite struct BundledListsTests {
    @Test func everyListIsThereWithItsTitles() async throws {
        let lists = BundledLists(bundled)
        let all = await lists.lists()
        #expect(all.count == 15)
        #expect(all.filter(\.isRow).map(\.id) == ["nyt-tv-100", "national-film-registry-latest"])
        for l in all {
            let items = await lists.items(l)
            #expect(items.count == l.count, "\(l.id)")
            #expect(Set(items.map(\.id)).count == items.count, "\(l.id) lists a title twice")
        }
    }

    @Test func badgesSayWhatTheOrderIs() async throws {
        let all = await BundledLists(bundled).lists()
        func badge(_ id: String) throws -> String? { let l = try #require(all.first { $0.id == id }); return l.badge(l.head[0]) }
        #expect(try badge("nyt-tv-100") == "1")
        #expect(try badge("criterion-collection") != nil)
        #expect(try badge("national-film-registry") == nil)
        #expect(try badge("tiff-peoples-choice").flatMap(Int.init).map { $0 > 1970 } == true)
        let nyt = try #require(all.first), m = nyt.meta(nyt.head[0])
        #expect(m.type == "series" && m.name == "Breaking Bad" && m.poster == "https://images.metahub.space/poster/small/tt0903747/img")
    }

    @Test func aListIsSorted() async throws {
        let all = await BundledLists(bundled).lists()
        let l = try #require(all.first { $0.id == "sight-and-sound-2022" })
        let years = CuratedList.sorted(l.head, .oldest).compactMap(\.year)
        #expect(years == years.sorted() && !years.isEmpty)
        #expect(CuratedList.sorted(l.head, .order) == l.head)
    }

    @Test func theRegistryHasItsNotes() async {
        let (notes, years) = await BundledLists(bundled).registry()
        #expect(years["tt0050086"] == 2012)
        #expect(notes["tt0050086"]?.note?.hasPrefix("Considered to be one of the best westerns") == true)
        #expect(notes.values.contains { $0.crew?.isEmpty == false })
    }

    @Test func studiosAndNetworks() async {
        let lists = BundledLists(bundled)
        let top = await lists.brands(.studio), all = await lists.brands(.studio, all: true)
        #expect(top.first?.name == "Universal Pictures" && top.first?.logo?.hasPrefix("https://image.tmdb.org/t/p/w300/") == true)
        #expect(all.count > top.count)
        #expect(Brand.sorted(all, .alpha, text: "pixar").first?.name == "Pixar")
        let us = Brand.sorted(all, .titles, country: "US")
        #expect(us.allSatisfy { $0.country == "US" } && us[0].count >= us[1].count)
        #expect(Brand.countries(all).first == "US")
        #expect(await lists.brands(.network).allSatisfy { $0.kind == "tv" })
    }

    @Test func withoutTheFilesNothingIsListed() async {
        let none = BundledLists(BundledFiles { _ in nil })
        #expect(await none.lists().isEmpty)
        #expect(await none.brands(.studio).isEmpty)
        #expect(await Awards(none).of(person: "Meryl Streep").isEmpty)
    }
}

@Suite struct AwardsTests {
    private static let lists = BundledLists(bundled)
    private static let awards = Awards(lists)

    @Test func everyAwardHasAHistory() async {
        let all = await Self.lists.awards()
        #expect(all.count == 18)
        for a in all {
            let h = await Self.awards.history(a)
            #expect(!h.isEmpty && h.allSatisfy { !$0.winners.isEmpty }, "\(a.type)")
            #expect(await !Self.awards.summary(a).films.isEmpty, "\(a.type)")
        }
    }

    @Test func theOscars() async throws {
        let oscar = try #require(await Self.lists.awards().first)
        let history = await Self.awards.history(oscar)
        let best = try #require(history.first)
        #expect(best.category.name == "Best Picture" && !best.isSeries)
        let parasite = try #require(best.winners.first { $0.work == "Parasite" })
        #expect(parasite.nominees.contains { $0.title == "Joker" })
        let (films, people) = await Self.awards.summary(oscar)
        #expect(films.contains { $0.name == "Joker" } && films.allSatisfy { $0.id.hasPrefix("tt") })
        #expect(Set(films.map(\.id)).count == films.count)
        #expect(people.first { $0.role == .director }?.name == "John Ford")
        #expect(people.filter { $0.role == .actor }.count == 18)
        #expect(AwardHistory.filtered(history, decade: 1990, text: "titanic").allSatisfy { $0.winners.allSatisfy { (1990..<2000).contains($0.year) } })
        #expect(AwardHistory.filtered(history, decade: nil, text: "no such film").isEmpty)
    }

    @Test func whatAPersonWon() async throws {
        let meryl = await Self.awards.of(person: "Meryl Streep")
        let oscar = try #require(meryl.first { $0.award.type == "oscar" })
        #expect(oscar.wins == 3)
        #expect(Set(oscar.entries.map { "\($0.work ?? "")\($0.year)\($0.category)" }).count == oscar.entries.count)
        // Accents and case don't matter.
        #expect(await !Self.awards.of(person: "penelope cruz").isEmpty)
        #expect(await Self.awards.of(person: "Nobody Atall").isEmpty)
        #expect(await Self.awards.of(person: "").isEmpty)
    }

    @Test func namesAreTakenApart() {
        #expect(Awards.names("Joel Coen & Ethan Coen") == ["Joel Coen", "Ethan Coen"])
        #expect(Awards.names("Bong Joon-ho and Han Jin-won, Netflix") == ["Bong Joon-ho", "Han Jin-won"])
        #expect(Awards.names("The Coen Brothers").isEmpty)
        #expect(Awards.plain("Pénélope  Cruz!") == "penelope cruz")
        #expect(Awards.role("Best Adapted Screenplay") == .writer && Awards.role("Lead Actress · Drama") == .actor && Awards.role("Best Picture") == nil)
    }

    @Test func aWinnerIsFoundByNameAndTrade() async throws {
        let http = web { ask in
            ask.path == "search/person" ? results([
                ["id": 1, "name": "Kate Winslett", "popularity": 99], ["id": 2, "name": "Kate Winslet", "known_for_department": "Directing", "popularity": 50],
                ["id": 3, "name": "Kate Winslet", "known_for_department": "Acting", "popularity": 5],
            ]) : nil
        }
        #expect(try await browsing(http).person(named: "Kate Winslet")?.id == 3)
        #expect(try await browsing(http).person(named: "Kate Winslet", role: .director)?.id == 2)
        #expect(try await browsing(http, profile: child(8)).person(named: "Kate Winslet") == nil)
    }
}

@Suite struct DiscoveryQueueTests {
    private static let tmdb = web { ask in
        let base = (ask.path.utf8.reduce(0) { $0 &+ Int($1) } + ask.query.sorted { $0.key < $1.key }.reduce(0) { $0 &+ $1.value.utf8.reduce(0) { $0 &* 7 % 9973 &+ Int($1) } }) * 100
        return results((0..<6).map { ask.path.hasSuffix("tv") || ask.path.hasPrefix("tv") ? show(base + $0) : film(base + $0, nil, ["overview": "What happens."]) })
    }

    @Test func theDayGivesTheSameQueue() async {
        let a = await browsing(Self.tmdb).queue(), b = await browsing(Self.tmdb).queue()
        #expect(a.count > 60 && a == b)
        #expect(Set(a.map(\.id)).count == a.count)
        // A little of everything from the start.
        #expect(Set(a.prefix(10).map(\.lane)).count >= 9)
        #expect(a.allSatisfy { Browsing.queueTags.contains($0.tag) || Genres.movie.map(\.name).contains($0.tag) })
        #expect(await !browsing(Self.tmdb).queue(page: 2).isEmpty)
    }

    @Test func aChildHasNone() async {
        #expect(await browsing(Self.tmdb, profile: child(8)).queue().isEmpty)
        #expect(await browsing(Self.tmdb, profile: child(8)).criticsPick() == nil)
    }

    @Test func withoutAKeyItIsCinemetas() async {
        let http = web { ask in ask.host == "v3-cinemeta.strem.io" ? ["metas": [["id": "tt1", "type": "movie", "name": "One", "poster": "p"]]] : nil }
        #expect(await browsing(http, key: nil).queue().map(\.id) == ["tt1"])
        #expect(await browsing(http, key: nil).queue(page: 2).isEmpty)
    }

    @Test func skippedComesBackInTwoWeeksAndRefusedNever() {
        let store = MemoryStore(), items = ["a", "b", "c"].map { QueueItem(meta: meta($0), tag: "", lane: "") }
        let now = QueueChoices(store, profile: "p1", clock: clock())
        now.skip("A")
        now.refuse("b")
        #expect(now.left(items).map(\.id) == ["c"])
        #expect(QueueChoices(store, profile: "p2", clock: clock()).left(items).count == 3)
        #expect(QueueChoices(store, profile: "p1", clock: clock("2027-01-04T12:00:00Z")).left(items).map(\.id) == ["c"])
        #expect(QueueChoices(store, profile: "p1", clock: clock("2027-01-06T12:00:00Z")).left(items).map(\.id) == ["a", "c"])
    }

    @Test func thePickIsTheDaysAndNotOneSeen() async throws {
        let first = try #require(await browsing(Self.tmdb).criticsPick())
        #expect(await browsing(Self.tmdb).criticsPick()?.id == first.id)
        #expect(await browsing(Self.tmdb).criticsPick(not: [first.id])?.id != first.id)
        #expect(await browsing(Self.tmdb).criticsPick(seen: SeenTitles(ids: [first.id]))?.id != first.id)
        #expect(await browsing(Self.tmdb, key: nil).criticsPick() == nil)
    }

    /// As accolade-badges.tsx has them.
    @Test func aTitleSaysWhichListsHaveIt() async {
        let lists = BundledLists(bundled)
        func said(_ id: String) async -> [String] { await lists.accolades(imdb: id).map { "\($0.badge) \($0.number)" } }
        #expect(await said("tt0088184") == ["Spine {n} 400", "Film Registry 2002", "Golden Leopard 1984"])
        #expect(await said("tt2024544") == ["Film Registry 2023", "Toronto People's Choice 2013"])
        #expect(await said("tt0000000").isEmpty)
        #expect(await said("kitsu:1").isEmpty)
    }
}
