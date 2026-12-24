import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct DiscoverTests {
    // MARK: The filter

    @MainActor private final class Asked { var states: [FilterState] = [] }

    @Test func changedTwiceItAsksOnceForTheLast() async throws {
        let asked = Asked()
        let n = Narrowed(pause: .milliseconds(60)) { asked.states.append($0); return GridModel(TitleGrid { _, _ in [] }) }
        n.follow(FilterState())
        n.follow(FilterState(genre: "Comedy"))
        n.follow(FilterState(genre: "Comedy", year: 1990))
        #expect(n.waits)
        try await Task.sleep(for: .milliseconds(250))
        #expect(asked.states == [FilterState(genre: "Comedy", year: 1990)])
        #expect(n.grid != nil && !n.waits)
    }

    @Test func clearedItAsksForNothingAndThePageIsBack() async throws {
        let asked = Asked()
        let n = Narrowed(pause: .milliseconds(40)) { asked.states.append($0); return GridModel(TitleGrid { _, _ in [] }) }
        n.follow(FilterState(genre: "Comedy"))
        n.follow(FilterState())
        try await Task.sleep(for: .milliseconds(150))
        #expect(asked.states.isEmpty)
        #expect(n.grid == nil && !n.waits)
    }

    @Test func theChoiceIsSaid() {
        let s = FilterState(kind: "tv", genre: "Comedy", year: 1990, service: "netflix", sort: .rated)
        #expect(!s.isClear)
        #expect(s.words == "\(tr("Shows")) · \(GenreNames.shown("Comedy")) · 1990s · Netflix · \(SortNames.shown("Top rated"))")
        #expect(FilterState().words.isEmpty)
        let w = s.wish(["movie", "tv"])
        #expect(w.kinds == ["tv"])
        #expect(w.service?.key == "netflix")
    }

    @Test func aSheetHasOnlyWhatThePageCanBeNarrowedBy() {
        var state = FilterState()
        let binding = Binding { state } set: { state = $0 }
        #expect(FilterOffer(kinds: ["movie"], genres: ["Comedy"], years: false).parts(binding).map(\.title) == [tr("Genre"), tr("Sort")])
        let parts = FilterOffer(kinds: ["movie", "tv"], genres: ["Comedy"], years: true, services: Array(StreamingService.all.prefix(2))).parts(binding)
        #expect(parts.map(\.title) == [tr("Type"), tr("Genre"), tr("Year"), tr("Service"), tr("Sort")])
        parts[2].chosen.wrappedValue = "1980"
        #expect(state.year == 1980)
        parts[2].chosen.wrappedValue = nil
        #expect(state.isClear)
    }

    // MARK: The order of the page

    private let everything: Set<DiscoverPart> = [.awards, .lists, .nyt, .registry, .studios, .networks, .people]
    private let rows = (0..<10).map { "r\($0)" }

    @Test func rowsByTasteComeFirst() {
        let all = DiscoverPart.order(rows, has: everything, PageRows())
        #expect(all.prefix(2) == [.row("r0"), .row("r1")])
        #expect(all.filter { if case .row = $0 { true } else { false } }.count == 10)
        #expect(all.count == 17)
        #expect(all.firstIndex(of: .awards)! < all.firstIndex(of: .lists)!)
        #expect(all.firstIndex(of: .lists)! < all.firstIndex(of: .people)!)
    }

    @Test func theProfilesOwnArrangementHolds() {
        let look = PageRows(order: ["special:people", "r3"], hidden: ["special:awards", "r1"])
        let all = DiscoverPart.order(rows, has: everything, look)
        #expect(!all.contains(.awards) && !all.contains(.row("r1")))
        #expect(all.firstIndex(of: .people)! < all.firstIndex(of: .row("r3"))!)
    }

    @Test func whatIsNotThereLeavesNoGap() {
        #expect(DiscoverPart.order([], has: [], PageRows()).isEmpty)
        #expect(DiscoverPart.order(["r0"], has: [.awards], PageRows()) == [.row("r0"), .awards])
        #expect(FeedOrder.gaps(failed: 1, came: 4) == .each && FeedOrder.gaps(failed: 5, came: 1) == .once && FeedOrder.gaps(failed: 5, came: 0) == .all)
        #expect(FeedOrder.gaps(failed: 0, came: 0) == .each)
        // No rows of titles (no key yet): the others keep their order.
        #expect(DiscoverPart.order([], has: [.networks, .awards, .lists], PageRows()) == [.awards, .lists, .networks])
    }

    // MARK: Lists that come with the app

    /// The app beside the tests, where it was built: they don't run inside it.
    private final class Here {}
    nonisolated static let inApp = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "Harbor.app/Lists")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: inApp.deletingLastPathComponent().path))) func theListsAreInTheApp() async throws {
        let lists = BundledLists(BundledFiles(folder: Self.inApp)), awards = await lists.awards()
        #expect(await lists.lists().count > 10)
        #expect(awards.count == 18)
        #expect(await !lists.brands(.studio).isEmpty)
        #expect(await !Awards(lists).summary(try #require(awards.first)).films.isEmpty)
    }

    @Test func fewTitlesOfAServiceAreOneRowWithoutPlaces() {
        func films(_ n: Int) -> [TitleRef] { (0..<n).map { TitleRef(id: "tt\($0)", type: "movie", name: "\($0)") } }
        #expect(ServicePage.rows([], ten: "ten", few: "few", more: "more").isEmpty)
        #expect(ServicePage.rows(films(9), ten: "ten", few: "few", more: "more").map(\.title) == ["few"])
        #expect(ServicePage.rows(films(10), ten: "ten", few: "few", more: "more").map(\.title) == ["ten"])
        let all = ServicePage.rows(films(25), ten: "ten", few: "few", more: "more")
        #expect(all.map(\.items.count) == [10, 15])
        #expect(all.map(\.ranked) == [true, false])
    }
}

/// The models a session has outlive it where a page keeps one: a key or a setting changes, and another session is made.
@MainActor
struct KeptModelTests {
    private func session(_ app: AppModel, kid: Bool = false) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Ada", avatar: nil, color: "#fff", isPrimary: true, shareWith: nil, kid: kid, age: kid ? 7 : nil),
                      profiles: [], settings: nil, descriptors: [], tmdbKey: nil, watched: [], model: app, service: "http://127.0.0.1:1")
    }

    @Test func whoseSessionIsGoneAskNothing() async {
        let app = AppModel(), film = TitleRef(id: "tmdb:movie:1", type: "movie", name: "Film")
        var s: BrowseSession? = session(app)
        weak let gone = s
        let extras = s!.extras, picks = s!.picks, around = s!.around(.year(1994), "movie"), cards = s!.cards
        s = nil
        #expect(gone == nil)
        extras.start(hero: [])
        extras.queue.load()
        extras.queue.show("1")
        extras.drop({ _ in true }, queueOpen: false)
        picks.load(app, hero: [])
        around.start(app)
        around.pick(1990)
        #expect(await cards.learn(film) == .init())
        #expect(cards.silent && !cards.isSaved(film) && !cards.onDisk(film))
        #expect(extras.pick == nil && extras.queue.items.isEmpty && picks.items.isEmpty && around.titles == nil && around.honoured.isEmpty)
    }

    /// A child's asks for nothing, so its load is over at once.
    @Test func aLoadKeepsItsSessionUntilItIsDone() async throws {
        let app = AppModel()
        var s: BrowseSession? = session(app, kid: true)
        weak let gone = s
        let extras = s!.extras
        extras.start(hero: [])
        s = nil
        #expect(gone != nil)
        for _ in 0..<200 where gone != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(gone == nil)
        // It is known that there is no pick.
        #expect(extras.pick == .some(nil))
        #expect(!extras.queue.loading)
    }
}
