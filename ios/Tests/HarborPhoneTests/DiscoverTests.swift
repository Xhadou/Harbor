@testable import HarborKit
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
        for _ in 0..<3000 where n.waits { try await Task.sleep(for: .milliseconds(10)) }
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
        #expect(s.words == "\(tr("Shows")) · \(GenreNames.shown("Comedy")) · 1990–1999 · Netflix · \(SortNames.shown("Top rated"))")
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

    // MARK: Asked for again

    private struct Refused: Error {}
    private func film(_ id: String) -> Meta { Meta(id: id, type: "movie", name: id, poster: "https://pictures.example/\(id).jpg") }
    /// A page of one row, which says how often it was asked for.
    private func page(_ asked: Counter, _ give: @escaping @Sendable (Int) async throws -> [Meta]) -> FeedModel {
        FeedModel(RowsLoader([RowSpec("one", "One") { p in await asked.up(); return try await give(p) }], rules: RowRules(least: 1, fullPage: 1)))
    }
    private func session() -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Ada", color: "#fff", isPrimary: false), profiles: [], settings: nil, descriptors: [], tmdbKey: nil, watched: [], model: AppModel(), service: "http://127.0.0.1:1")
    }
    private func settled(_ f: FeedModel) async { for _ in 0..<3000 where f.state == .loading { try? await Task.sleep(for: .milliseconds(10)) } }

    @Test func pulledDownAPageIsAskedForFromTheStart() async {
        for empty in [false, true] {
            let s = session(), asked = Counter(), one = film("tt1")
            let old = page(asked) { _ in empty ? [] : [one] }
            s.feeds[.kids] = old
            old.start()
            await settled(old)
            #expect(old.state == (empty ? .empty : .ready))
            let before = await asked.n
            let next = await s.renew(.kids) { page(asked) { _ in [one] } }
            #expect(await asked.n > before)
            // It is over when the answer is there, and the place has the new rows from then on.
            #expect(next.state == .ready && next.rows.map(\.key) == ["one"])
            #expect(s.feed(.kids) === next)
        }
    }

    @Test func whatIsThereStaysWhereNothingNewCouldBeHad() async {
        let s = session(), asked = Counter(), one = film("tt1"), old = page(asked) { _ in [one] }
        s.feeds[.kids] = old
        old.start()
        await settled(old)
        let next = await s.renew(.kids) { page(asked) { _ in throw Refused() } }
        #expect(next === old && s.feed(.kids) === old && old.state == .ready)
    }

    /// A pull on a bad line: one row comes, the others keep what they had.
    @Test func aPoorerAnswerTakesNothingAway() async {
        func feed(_ from: Int, _ bad: Set<String>) -> FeedModel {
            let specs = ["a", "b", "c"].map { k in
                RowSpec(k, k) { p in if bad.contains(k) { throw Refused() }; return (0..<20).map { Meta(id: "\(k)\(from + (p - 1) * 20 + $0)", type: "movie", name: k, poster: "p") } }
            }
            return FeedModel(RowsLoader(specs, rules: RowRules(least: 1, fullPage: 1), fallback: [RowSpec("poor", "Poor", pages: false) { _ in [Meta(id: "poor", type: "movie", name: "Poor", poster: "p")] }],
                                        hero: { if bad.isEmpty { return [Meta(id: "hero", type: "movie", name: "Hero")] }; throw Refused() }), tells: true)
        }
        let s = session(), old = feed(0, [])
        s.feeds[.movies] = old
        old.start()
        await settled(old)
        let next = await s.renew(.movies) { feed(100, ["b", "c"]) }
        for _ in 0..<3000 where next.rows.contains(where: \.failed) || next.rows.count < 3 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(next !== old && next.rows.map(\.key) == ["a", "b", "c"] && next.missing == 0 && !next.rows.contains(where: \.failed))
        #expect(next.rows.map { $0.items.first?.id } == ["a100", "b0", "c0"])
        #expect(next.hero.map(\.id) == ["hero"])
        // The row that stayed goes on where it was.
        #expect(await next.next("b") == .failed)
        // Nothing came at all: not even the lists that stand in for TMDB's take the page's place.
        #expect(await s.renew(.movies) { feed(200, ["a", "b", "c"]) } === next)
    }

    @Test func aReplacedPageWaitsForNothing() async {
        let s = session(), asked = Counter(), one = film("tt1")
        weak var loader: RowsLoader?
        do {
            let l = RowsLoader([RowSpec("one", "One") { _ in await asked.up(); return [one] }], rules: RowRules(least: 1, fullPage: 1)), old = FeedModel(l)
            loader = l
            s.feeds[.kids] = old
            old.start()
            await settled(old)
        }
        #expect(loader != nil)
        _ = await s.renew(.kids) { page(asked) { _ in [one] } }
        for _ in 0..<3000 where loader != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(loader == nil)
    }

    /// A pull on a slow line: three rows are there after a while, the rest later. The full page stays until then.
    @Test func aFullPageIsNotReplacedByAPartOfOne() async {
        let let4 = Counter()
        func feed(_ waits: Bool) -> FeedModel {
            FeedModel(RowsLoader(["a", "b", "c", "d"].map { k in
                RowSpec(k, k) { _ in while waits, k == "d", await let4.n == 0 { try await Task.sleep(for: .milliseconds(5)) }; return [Meta(id: k, type: "movie", name: k, poster: "p")] }
            }, rules: RowRules(least: 1, fullPage: 1)), patience: 0)
        }
        let s = session(), old = feed(false), new = feed(true)
        s.feeds[.movies] = old
        old.start()
        for _ in 0..<3000 where !old.settled { try? await Task.sleep(for: .milliseconds(10)) }
        let pull = Task { await s.renew(.movies) { new } }
        for _ in 0..<3000 where new.rows.count < 3 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(new.state == .ready && !new.settled && s.feed(.movies) === old)
        await let4.up()
        #expect(await pull.value === new && new.rows.count == 4 && s.feed(.movies) === new)
    }

    /// "See all" opened during a pull shows the feed that was there, and its next titles still come.
    @Test func aReplacedFeedGoesOnWhileAPageShowsIt() async {
        let s = session(), asked = Counter(), all = (0..<80).map { film("tt\($0)") }
        let old = page(asked) { p in Array(all[(p - 1) * 20..<p * 20]) }
        s.feeds[.kids] = old
        old.start()
        await settled(old)
        old.shows(true)
        _ = await s.renew(.kids) { page(asked) { _ in all } }
        #expect(await old.next("one") == .came(10))
        for _ in 0..<3000 where old.rows.first?.items.count != 30 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(old.rows.first?.items.count == 30)
    }

    /// Left for a title and come back to, it listens again.
    @Test func aReplacedFeedIsTakenUpAgain() async {
        let s = session(), asked = Counter(), all = (0..<80).map { film("tt\($0)") }
        let old = page(asked) { p in Array(all[(p - 1) * 20..<p * 20]) }
        s.feeds[.kids] = old
        old.shows(true)
        for _ in 0..<3000 where !old.settled { try? await Task.sleep(for: .milliseconds(10)) }
        old.shows(false)
        _ = await s.renew(.kids) { page(asked) { _ in all } }
        let before = await asked.n
        old.shows(true)
        #expect(await old.next("one") == .came(10))
        for _ in 0..<3000 where old.rows.first?.items.count != 30 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(old.rows.first?.items.count == 30)
        // The next page only, not the first again.
        #expect(await asked.n == before + 1)
    }

    /// The page and its last card ask together, and the row's own shelf may have before them.
    @Test func aRowIsAskedForItsNextPageOnce() async {
        for shelfFirst in [false, true] {
            let asked = Counter(), answers = Counter(), all = (0..<60).map { film("tt\($0)") }
            // The second page answers when it is let.
            let feed = page(asked) { p in while p == 2, await answers.n == 0 { try await Task.sleep(for: .milliseconds(5)) }; return Array(all[(p - 1) * 20..<p * 20]) }
            feed.start()
            await settled(feed)
            var calls = 0
            // Without an end to it, a fault here would hang the run.
            let end = RowEnd { calls += 1; return calls > 500 ? .failed : await feed.next("one") }
            if shelfFirst { feed.more("one"); for _ in 0..<6000 where await asked.n < 2 { try? await Task.sleep(for: .milliseconds(5)) } }
            let a = end.more(), b = end.more()
            try? await Task.sleep(for: .milliseconds(100))
            await answers.up()
            await a.value
            await b.value
            #expect(await asked.n == 2)
            #expect(calls == 1 && !end.stuck)
        }
    }

    @Test func aPageThatIsLeftAsksNoMore() async {
        let asked = Counter(), all = (0..<20).map { film("tt\($0)") }
        // Every further page has only what is there, and takes a moment: the asking below must not be over before it is looked at.
        let feed = page(asked) { p in if p > 1 { try? await Task.sleep(for: .milliseconds(10)) }; return all }
        feed.start()
        await settled(feed)
        var calls = 0
        let end = RowEnd { calls += 1; return calls > 3000 ? .failed : await feed.next("one") }, task = end.more()
        for _ in 0..<6000 where await asked.n < 4 { try? await Task.sleep(for: .milliseconds(5)) }
        end.stop()
        await task.value
        let then = await asked.n
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await asked.n == then && !end.stuck)
    }

    @Test func aRowThatCouldNotGoOnSaysSoAndCanBeAskedAgain() async {
        let asked = Counter(), all = (0..<60).map { film("tt\($0)") }
        // The second page is refused once.
        let feed = page(asked) { p in if p == 2, await asked.n == 2 { throw Refused() }; return Array(all[(p - 1) * 20..<p * 20]) }
        feed.start()
        await settled(feed)
        let end = RowEnd { await feed.next("one") }
        await end.more().value
        #expect(end.stuck && feed.rows.first?.items.count == 20)
        await end.more().value
        #expect(!end.stuck)
        for _ in 0..<3000 where feed.rows.first?.items.count == 20 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(feed.rows.first?.items.count == 30)
    }

    @Test func aGridThatCouldNotGoOnSaysSoAndCanBeAskedAgain() async {
        let asked = Counter(), all = (0..<40).map { film("tt\($0)") }
        let grid = GridModel(TitleGrid { p, _ in await asked.up(); if await asked.n == 2 { throw Refused() }; return Array(all[(p - 1) * 20..<p * 20]) })
        await grid.next()
        #expect(!grid.stuck)
        await grid.next()
        #expect(grid.stuck && grid.items.count == 20)
        await grid.next()
        #expect(!grid.stuck && grid.items.count == 40)
    }

    @Test func aVisitCutShortIsGoneOnWith() async {
        let people = (0..<20).map { AwardWinner(name: "P\($0)", role: .actor, work: "W", year: 2000, wins: 1) }, asked = Counter(), found = Honoured()
        let ask: @Sendable (AwardWinner) async throws -> PersonHit? = { w in
            await asked.up()
            // The second lot is under way when the page is left.
            if await asked.n > 8, await asked.n <= 16 { try await Task.sleep(for: .milliseconds(300)) }
            return try PersonHit(JSON(parsing: #"{"id":\#(w.name.dropFirst()),"name":"\#(w.name)"}"#))
        }
        let visit = Task { await found.learn(people, ask) }
        for _ in 0..<6000 where found.known.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        visit.cancel()
        await visit.value
        #expect(found.known.count == 8)
        await found.learn(people, ask)
        #expect(found.known.count == 20)
        // Everyone is known: nobody is asked about again.
        let before = await asked.n
        await found.learn(people, ask)
        #expect(await asked.n == before)
    }

    @Test func theCountryStaysUntilTheKindIsAnother() async {
        let list = BrandList(.studio)
        await list.load { _ in [] }
        list.country = "FR"
        // Back from a studio's page.
        await list.load { _ in [] }
        #expect(list.country == "FR")
        list.kind = .network
        await list.load { _ in [] }
        #expect(list.country == nil)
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
        for _ in 0..<3000 where gone != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(gone == nil)
        // It is known that there is no pick.
        #expect(extras.pick == .some(nil))
        #expect(!extras.queue.loading)
    }
}
