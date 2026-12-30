@testable import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct SourcesTests {
    private func source(_ words: String, addon: String = "Ember", torrent: Bool = false, held: Bool = false) -> ScoredStream {
        var s = AddonStream(json: .object([
            "name": .string(words), "title": .string(words),
            torrent ? "infoHash" : "url": .string(torrent ? String(repeating: "a", count: 40) : "https://example.com/\(words.hashValue).mkv")
        ]))
        s.addonId = addon.lowercased(); s.addonName = addon; s.addonUrl = "https://\(addon.lowercased()).example"
        var p = StreamParser.parse(s)
        if held { p.cached[.tb] = true }
        return ScoredStream(parsed: p, score: 0, reasons: [], tier: .rough)
    }
    private func rows(_ s: [ScoredStream]) -> [TableSource] { SourceTable.readList(s, isEpisode: false, isAnime: false) }

    @Test func aRowSaysHowSoonItPlaysAndWhoSharesIt() {
        func start(_ s: ScoredStream, _ services: [(slug: DebridSlug, name: String)], queuedOn: String? = nil) -> SourceStart { SourceStart(s.parsed, services: services, queuedOn: queuedOn) }
        let torbox = [(slug: DebridSlug.tb, name: "TorBox")], words = "Film 1080p WEB-DL 4.1 GB 👤 41"
        let held = start(source(words, torrent: true, held: true), torbox)
        #expect(held.atOnce && held.words == "Instant" && held.held == "Cached on TorBox" && held.seeders == "41 seeders")
        #expect(start(source(words, torrent: true), torbox).words == "Not cached yet")
        #expect(start(source(words, torrent: true), torbox, queuedOn: "TorBox").words == "Queued on TorBox")
        #expect(start(source(words, torrent: true), []).words == "P2P")
        // An addon's own link: it plays, unless the addon says that it must be fetched first.
        #expect(start(source(words), []).atOnce && start(source(words), []).held == nil && start(source(words), []).seeders == "41 seeders")
        #expect(!start(source("[TB download] " + words), []).atOnce)
        #expect(start(source("Something"), []).seeders == nil)
    }

    @Test func theBestMatchIsOnTopOfTheRest() {
        let all = [source("A 720p"), source("B 1080p"), source("C 2160p")], list = rows(all)
        let now = SourceOrder.bestFirst(list, best: all[2], sort: .default)
        #expect(now.rows.map(\.source) == [all[2], all[0], all[1]])
        #expect(now.best == list[2].id)
    }

    @Test func anOrderSomebodyChoseIsLeftAlone() {
        let all = [source("A 720p"), source("C 2160p")], list = rows(all)
        let now = SourceOrder.bestFirst(list, best: all[1], sort: .sizeDesc)
        #expect(now.rows == list && now.best == nil)
        #expect(SourceOrder.bestFirst(list, best: nil, sort: .default).rows == list)
    }

    @Test func aFilterKeepsWhatFitsAndLetsGoOfTheBestThatDoesNot() {
        let all = [source("A 720p"), source("B 1080p"), source("C 2160p")], list = rows(all)
        let fits = SourceTable.listed(list, [.resolution: "1080p"], by: .default, ranked: true, rank: [:])
        #expect(fits.map(\.source) == [all[1]])
        #expect(SourceOrder.bestFirst(fits, best: all[2], sort: .default).best == nil)
        #expect(SourceTable.menus(list, [:]).first { $0.key == .resolution }?.options.map(\.value) == ["4K", "1080p", "720p"])
    }

    @Test func playLooksForItselfOnlyWhereTheSettingsLetIt() {
        for (quick, stage) in [(true, SourceFinder.Stage.looking), (false, .list)] {
            let app = AppModel()
            app.settings = ["instantPlay": .bool(quick)]
            app.launch(film)
            guard case .sources(let r)? = app.pages.last?.page else { Issue.record("no sources"); continue }
            #expect(SourceFinder(r).stage == stage)
        }
    }

    private var film: SourcesRequest { SourcesRequest(title: TitleRef(id: "local:1", type: "movie", name: "Film"), videoId: "local:1") }
    private var looking: SourcesRequest { var r = film; r.auto = AutoPick(best: true); return r }

    /// An app whose addons, by name, answer with these sources; "slow" waits until it is let go.
    private func app(_ addons: [String: String], slow: DispatchSemaphore? = nil) async throws -> (AppModel, Loopback) {
        let web = try await Loopback { q in
            let name = String(q.path.split(separator: "/")[0])
            if name == "slow" { slow?.wait() }
            return .text(#"{"streams":[\#(addons[name] ?? "")]}"#, type: "application/json")
        }
        let app = AppModel()
        app.addons = addons.keys.sorted().map { Addon(base: "\(web.origin)/\($0)", name: $0, resources: [.init(name: "stream", types: nil, prefixes: nil)], id: $0) }
        return (app, web)
    }
    /// It opens in a browser, so it can't start by itself.
    private func page(_ n: Int) -> String { #"{"name":"Film 1080p","title":"Film 2024 1080p WEB-DL","externalUrl":"https://example.com/\#(n)"}"# }

    @Test func nothingToPickByItselfOpensTheList() async throws {
        for (found, rows) in [(page(1), 1), ("", 0)] {
            let (app, web) = try await app(["fast": found]), f = SourceFinder(looking)
            var played = false
            await f.search(app) { _, _ in played = true }
            #expect(f.stage == .list && !played)
            #expect(f.rows.count == rows)
            #expect(web.requests.contains { $0.path.contains("/stream/") })
        }
    }

    @Test func aSearchThatGivesUpShowsTheListWhileTheRestStillComes() async throws {
        let gate = DispatchSemaphore(value: 0), (app, web) = try await app(["fast": page(1), "slow": page(2)], slow: gate)
        defer { _ = web }
        let f = SourceFinder(looking), search = Task { await f.search(app) }
        await until { f.desk.pending == ["slow"] }
        #expect(f.stage == .looking)
        f.desk.leaveToViewer()
        await until { f.stage == .list }
        #expect(f.stage == .list && !f.desk.done)
        gate.signal()
        await search.value
        #expect(f.stage == .list && f.rows.count == 2)
    }

    /// "No sources found" is said once everybody has answered, not before and not while they are asked anew.
    @Test func thereAreNoneOnlyOnceAllHaveAnswered() async throws {
        let gate = DispatchSemaphore(value: 0), (app, web) = try await app(["fast": "", "slow": ""], slow: gate)
        defer { _ = web }
        let f = SourceFinder(film), search = Task { await f.search(app) }
        await until { f.desk.pending == ["slow"] }
        #expect(f.stage == .list && f.rows.isEmpty && !f.none)
        gate.signal()
        await search.value
        #expect(f.none)
        f.turn += 1
        let again = Task { await f.search(app) }
        await until { f.desk.pending == ["slow"] }
        #expect(!f.none)
        gate.signal()
        await again.value
        #expect(f.none)
    }

    /// Straight after a film its page still goes: a sheet that came up then filled the screen.
    @Test func afterAFilmTheSheetWaitsForThePage() async {
        let after = AfterFilm()
        await after.follow(film: false)
        #expect(after.rests)
        await after.follow(film: true)
        #expect(!after.rests)
        // Another film before the moment is over.
        let soon = Task { await after.follow(film: false) }
        soon.cancel()
        await soon.value
        #expect(!after.rests)
        let began = ContinuousClock.now
        await after.follow(film: false)
        #expect(after.rests && ContinuousClock.now - began > .milliseconds(400))
    }

    private func until(_ so: () -> Bool) async { for _ in 0..<1500 where !so() { try? await Task.sleep(for: .milliseconds(20)) } }

    @Test func whoHasNobodyToAskIsLedToAddons() {
        #expect(SourceFinder.ends(raw: 0, saved: false, findsNothing: true, mayAdd: true) == .nobody)
        // A child can't add one, and what is saved plays without.
        #expect(SourceFinder.ends(raw: 0, saved: false, findsNothing: true, mayAdd: false) == .list)
        #expect(SourceFinder.ends(raw: 0, saved: true, findsNothing: true, mayAdd: true) == .list)
    }

    @Test func aTorrentWithoutAServiceIsNotOpened() {
        let f = SourceFinder(SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"))
        #expect(!f.allows(rows([source("Film 1080p", torrent: true)])[0], AppModel()))
        #expect(f.trouble == "direct-torrent-disabled")
        #expect(f.allows(rows([source("Film 1080p")])[0], AppModel()))
        #expect(f.trouble == nil)
    }

    @Test func theChosenSourceIsWhatIsPlayedFromWhereItWasLeft() {
        let app = AppModel(), all = [source("Show S02E04 1080p"), source("Show S02E04 2160p", addon: "Lantern")]
        let e = Video(id: "tt9:2:4", title: "Four", season: 2, episode: 4)
        app.play(all[1], for: SourcesRequest(title: TitleRef(id: "tt9", type: "series", name: "Show"), videoId: e.id, episode: e, startMs: 90_000), meta: nil, others: all)
        let now = app.playback
        #expect(now?.title.id == "tt9" && now?.videoId == "tt9:2:4")
        #expect(now?.source == all[1].parsed && now?.addon == "Lantern")
        #expect(now?.startMs == 90_000)
    }
}
