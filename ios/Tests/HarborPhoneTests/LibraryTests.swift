import Foundation
@testable import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct LibraryTests {
    private func entry(_ id: String, _ type: String = "movie", day: Int = 1, year: Int? = nil, state: LibState? = nil) throws -> LibraryEntry {
        // As it stands on disk: the rules' own way of making one is theirs.
        var o: [String: Any] = ["item": ["id": id, "name": id, "type": type, "removed": false, "temp": false, "mtime": ""] as [String: Any], "ids": [id], "date": 1_700_000_000_000 + day * 86_400_000, "watched": false, "progress": 0]
        if let year { o["year"] = year }
        return try JSONDecoder().decode(LibraryEntry.self, from: JSONSerialization.data(withJSONObject: o))
    }

    private func session(_ app: AppModel, _ id: String = UUID().uuidString, kid: Bool = false, age: Int = 7) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: id, name: id, color: "#fff", isPrimary: true, kid: kid, age: kid ? age : nil), profiles: [], settings: nil, descriptors: [], tmdbKey: nil,
                      watched: [], model: app, service: "http://127.0.0.1:1", http: Held(open: true))
    }

    /// A show's entry knows only the episode that was on last.
    @Test func aShowOnTheWatchlistIsNotCalledWatched() throws {
        var film = try entry("tt1"), show = try entry("tt2", "series")
        film.watched = true; show.watched = true
        #expect(EntryWords.line(film, year: 1999, history: false).hasSuffix(tr("Watched")))
        #expect(!EntryWords.line(show, year: 2008, history: false).contains(tr("Watched")))
        #expect(EntryWords.line(show, year: 2008, history: true).contains(tr("Watched")))
    }

    // MARK: Counts

    @Test func theListHasThePlacesAProfileHasWithTheirCounts() {
        let all = LibraryLine.lines(places: [.library, .collections, .downloads, .calendar], saved: 12, downloads: 3, collections: 2, history: 40, news: 1)
        #expect(all.map(\.part) == [.watchlist, .downloads, .collections, .history, .calendar])
        #expect(all.map(\.count) == [12, 3, 2, 40, 1])
        // Hidden or held by a PIN, a place isn't in the list, and nothing is counted of it.
        let some = LibraryLine.lines(places: [.library, .downloads], saved: 0, downloads: 0, collections: 2, history: 0, news: 4)
        #expect(some.map(\.part) == [.watchlist, .downloads, .history])
        #expect(some.map(\.count) == [0, 0, 0])
        #expect(LibraryLine.lines(places: [.library, .calendar], saved: 1, downloads: 0, collections: 0, history: 0, news: 0).last?.count == nil)
        // Letterboxd's watchlist is a place of its own where an address of it is installed.
        #expect(LibraryLine.lines(places: [], saved: 0, downloads: 0, collections: 0, history: 0, news: 0, letterboxd: true).map(\.part) == [.watchlist, .history, .letterboxd])
    }

    // MARK: Sort and filter

    @Test func whatIsAskedOfTheListIsWhatItShows() throws {
        let all = [try entry("Brazil", day: 3, year: 1985), try entry("Alien", day: 1, year: 1979), try entry("Dark", "series", day: 5, year: 2017)]
        #expect(LibraryView(byDate: false).groups(all).flatMap(\.items).map(\.id) == ["Dark", "Brazil", "Alien"])
        #expect(LibraryView(sort: .title).groups(all).flatMap(\.items).map(\.id) == ["Alien", "Brazil", "Dark"])
        #expect(LibraryView(sort: .year).groups(all).flatMap(\.items).map(\.id) == ["Dark", "Brazil", "Alien"])
        #expect(LibraryView(kind: .movie, text: "al").groups(all).flatMap(\.items).map(\.id) == ["Alien"])
        #expect(LibraryView(kind: .series, text: "al").groups(all).isEmpty)
    }

    @Test func eachListIsNarrowedOnItsOwn() {
        let s = session(AppModel())
        s[.saved].kind = .movie
        s[.history].text = "dune"
        #expect(s[.saved].text.isEmpty && s[.history].kind == .all && s[.history].text == "dune" && s[.saved].kind == .movie)
        #expect(LibraryView(kind: .movie).isNarrowed && LibraryView(hideWatched: true).isNarrowed && !LibraryView(sort: .title).isNarrowed)
    }

    // MARK: Where something is removed from

    @Test func historyIsRemovedWhereItIsKept() throws {
        let mine = try entry("tt1"), anime = try entry("kitsu:1", "series"), theirs = try entry("tt9")
        let here = [mine, anime]
        #expect(HistoryPlace.of(mine, in: here, stremio: true) == .stremio)
        #expect(HistoryPlace.of(mine, in: here, stremio: false) == .harbor)
        // Stremio can't forget an anime by its own number; a profile's own record can.
        #expect(HistoryPlace.of(anime, in: here, stremio: true) == nil)
        #expect(HistoryPlace.of(anime, in: here, stremio: false) == .harbor)
        // Only a tracker has it.
        #expect(HistoryPlace.of(theirs, in: here, stremio: true) == nil && HistoryPlace.of(theirs, in: here, stremio: false) == nil)
    }

    /// Everything the question says is forgotten is, however the profile watches.
    private func forgets(inStremio: Bool, answers: Bool = true, writes: Bool = true, film: Bool = false) async throws -> (app: AppModel, asked: [String], edits: [VaultEdit], done: Bool) {
        let app = AppModel(), id = UUID().uuidString, e3 = SeasonEpisode(season: 1, episode: 3), t = nowMs() - 60_000
        app.comeIn(Profile(syncId: id, name: id, color: "#fff", isPrimary: false)); app.stepOut()
        let p = try #require(app.active), title = TitleRef(id: "tt1", type: film ? "movie" : "series", name: "Title")
        app.watching.turn(to: p)
        app.watching.saved(PlaceNow(id: "tt1", type: title.type, name: "Title", poster: nil, videoId: film ? "tt1" : "tt1:1:3", offsetMs: 2_400_000, durationMs: 7_200_000, t: t), finished: false, resting: true)
        app.watching.saved(PlaceNow(id: "tt2", type: "movie", name: "Other", poster: nil, videoId: "tt2", offsetMs: 2_400_000, durationMs: 7_200_000, t: t), finished: false, resting: true)
        // The login's: another's where it is shared.
        app.library = [LibItem(id: "tt1", name: "Title", type: title.type, mtime: isoOf(t), state: LibState(timeOffset: 2_400_000, duration: 7_200_000, videoId: film ? "tt1" : "tt1:1:3", flaggedWatched: 1, timesWatched: 1))]
        app.home.continueWatching = [ContinueItem(title: title, videoId: film ? "tt1" : "tt1:1:3", offsetMs: 2_400_000, durationMs: 7_200_000), ContinueItem(title: TitleRef(id: "tt2", type: "movie", name: "Other"), videoId: "tt2", offsetMs: 1, durationMs: 2)]
        #expect(app.leftMs(title, videoId: film ? "tt1" : "tt1:1:3") == 2_400_000)
        var asked: [String] = [], edits: [VaultEdit] = []
        let done = await app.forgetHistory(title, ["tt1", "tmdb:movie:1"], of: p, inStremio: inStremio ? { asked.append($0); return answers } : nil) { edits += $0; return writes }
        #expect(app.watching.left(["tt2"], nil) != nil && app.home.continueWatching.contains { $0.title.id == "tt2" })
        #expect((app.watching.left(["tt1"], film ? nil : e3) == nil) == done && (app.leftMs(title, videoId: film ? "tt1" : "tt1:1:3") == nil) == done)
        #expect(app.home.continueWatching.contains { $0.title.id == "tt1" } != done)
        return (app, asked, edits, done)
    }

    @Test(arguments: [true, false]) func aLoginsHistoryIsForgottenInStremioAndHere(_ film: Bool) async throws {
        // The account can't be written to just now: Stremio's copy is gone all the same.
        for writes in [true, false] {
            let r = try await forgets(inStremio: true, writes: writes, film: film)
            #expect(r.done && r.asked == ["tt1"])
            guard case .cleared(let ids, _)? = r.edits.first else { Issue.record("the episodes' places stay on the account"); return }
            #expect(ids.contains("tt1"))
            #expect(r.app.library[0].state?.timeOffset == 0 && r.app.library[0].state?.flaggedWatched == 0)
            // Read again, the library doesn't bring it back.
            #expect(KeptPlaces(library: r.app.library).all.isEmpty)
        }
        let failed = try await forgets(inStremio: true, answers: false, film: film)
        #expect(!failed.done && failed.edits.isEmpty && failed.app.library[0].state?.timeOffset == 2_400_000)
    }

    /// Without a login, and on one it shares: what it watched is its own record, and the login's library is not touched.
    @Test(arguments: [true, false]) func aProfilesOwnHistoryIsForgottenInHarbor(_ film: Bool) async throws {
        let r = try await forgets(inStremio: false, film: film)
        guard case .cleared? = r.edits.first else { Issue.record("not every place"); return }
        #expect(r.done && r.asked.isEmpty && r.app.library[0].state?.timeOffset == 2_400_000)
        #expect(try await !forgets(inStremio: false, writes: false, film: film).done)
    }

    // MARK: Taken back

    @Test func aTitleBroughtBackLeavesWhatWasAddedSince() async throws {
        let app = AppModel(), who = UUID().uuidString
        app.comeIn(Profile(syncId: who, name: who, color: "#fff", isPrimary: false)); app.stepOut()
        let s = session(app, who)
        app.browse = s
        let id = try s.collections.create("Rainy days", items: ["tt1", "tt2", "tt3"].map { .init(id: $0) })
        defer { app.store.remove("harbor.collections.\(who)") }
        app.takeOut("tt2", of: try #require(s.collections.collection(id)))
        #expect(s.mine.first?.items.map(\.id) == ["tt1", "tt3"])
        _ = try s.collections.add(.init(id: "tt4"), to: id)
        _ = try s.collections.rename(id, "Rainy nights")
        app.desk.takeBack()
        #expect(s.mine.first?.items.map(\.id) == ["tt1", "tt2", "tt3", "tt4"] && s.mine.first?.name == "Rainy nights")
    }

    @Test func whatWasRemovedCanBeBroughtBackOnce() async {
        let app = AppModel()
        var back = 0
        app.desk.offer("Removed", "bookmark") { back += 1 }
        #expect(app.desk.undo?.words == "Removed")
        app.desk.takeBack()
        app.desk.takeBack()
        #expect(back == 1 && app.desk.undo == nil)
        // Nobody else is offered it.
        app.desk.offer("Removed", "bookmark") { back += 1 }
        app.desk.close()
        app.desk.takeBack()
        #expect(back == 1)
    }

    @Test func aDeletedCollectionComesBackAsItWas() async throws {
        let app = AppModel(), s = session(app)
        let id = try s.collections.create("Rainy days", items: [.init(ref: TitleRef(id: "tt1", type: "movie", name: "One")), .init(ref: TitleRef(id: "tt2", type: "movie", name: "Two"))], description: "For Sundays")
        _ = try s.collectionRows.set(id, on: .home, true, known: [id])
        let was = try #require(s.collections.collection(id))
        let gone = try s.collections.removed(id, rows: s.collectionRows)
        #expect(s.collections.collection(id) == nil && s.collectionRows.pages(with: id).isEmpty)
        try s.collections.putBack(gone, rows: s.collectionRows)
        #expect(s.collections.collection(id) == was && s.collectionRows.pages(with: id) == [.home])
        // The tests share one store: nothing stays in it.
        _ = try s.collections.removed(id, rows: s.collectionRows)
    }

    // MARK: Without a connection

    @Test func whatWasReadStandsThereUntilItIsReadAgain() async throws {
        let app = AppModel(), id = UUID().uuidString, library = ProfileLibrary(saved: [try entry("tt1")], history: [try entry("tt2")])
        LibraryKeeper.keep(library, session(app, id).profile)
        await LibraryKeeper.settled()
        let next = session(app, id)
        LibraryKeeper.stand(in: next)
        #expect(next.library == library && next.isSaved(TitleRef(id: "tt1", type: "movie", name: "tt1")))
        let other = session(app)
        LibraryKeeper.stand(in: other)
        #expect(other.library == ProfileLibrary())
        // A child is let see another age's titles no more than another profile's.
        LibraryKeeper.keep(library, session(app, id + "k", kid: true, age: 12).profile)
        await LibraryKeeper.settled()
        let younger = session(app, id + "k", kid: true, age: 5)
        LibraryKeeper.stand(in: younger)
        #expect(younger.library == ProfileLibrary())
        // A profile that is gone leaves none of it, at whatever age.
        await app.forget([id, id + "k"])
        await LibraryKeeper.settled()
        for gone in [session(app, id), session(app, id + "k", kid: true, age: 12)] { LibraryKeeper.stand(in: gone); #expect(gone.library == ProfileLibrary()) }
    }
}

/// Keeps what it is handed, as iOS would.
@MainActor
private final class Kept: NoticeBox {
    var may: Bool?, answer = true, asks = 0, held: [PlannedNotice] = []
    init(may: Bool? = true) { self.may = may }
    func allowed() async -> Bool? { may }
    func ask() async -> Bool { asks += 1; may = answer; return answer }
    private var of: String?
    func put(_ all: [PlannedNotice], of profile: String, keeping: Set<String>) async { held = held.filter { keeping.contains($0.show) } + all; of = profile }
    func whose() async -> String? { held.isEmpty ? nil : of }
    func empty() async { held = [] }
}

@MainActor
struct ReminderTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }
    private func video(_ s: Int, _ e: Int, _ days: Double, exact: Bool = true) -> Video {
        let f = ISO8601DateFormatter(); var v = Video()
        v.id = "tt1:\(s):\(e)"; v.season = s; v.episode = e
        let d = now.addingTimeInterval(days * 86_400)
        v.released = exact ? f.string(from: d) : String(f.string(from: d).prefix(10)) + "T00:00:00.000Z"
        return v
    }

    @Test func onlyWhatIsStillToComeIsPlanned() {
        let r = Reminder(id: "tt1", name: "Show")
        let all = ReminderPlan.notices(r, [video(1, 1, -8), video(1, 2, -1), video(1, 3, 6), video(2, 1, 30), video(0, 1, 9)], now: now, calendar: utc)
        #expect(all.map(\.id) == ["reminder|tt1|1x3", "reminder|tt1|2x1"])
        #expect(all[0].words == tr("S{s} E{e} is out now", ["s": 1, "e": 3]) && all[1].words == tr("Season {n} has started", ["n": 2]))
        #expect(all[0].title == "Show" && all[0].sounds)
    }

    @Test func aWholeSeasonIsOneNotice() {
        let r = Reminder(id: "tt1", name: "Show", episodes: false, tone: .silent), whole = (1...8).map { video(3, $0, 5) }
        let all = ReminderPlan.notices(r, whole + [video(3, 9, 12)], now: now, calendar: utc)
        #expect(all.count == 1 && all[0].words == tr("Season {n} has started", ["n": 3]) && !all[0].sounds)
        let rest = ReminderPlan.notices(Reminder(id: "tt1", name: "Show"), (2...4).map { video(3, $0, 5) }, now: now, calendar: utc)
        #expect(rest.map(\.words) == [tr("{n} new episodes are out", ["n": 3])])
    }

    @Test func aDayWithoutATimeIsToldInTheMorning() throws {
        let one = try #require(ReminderPlan.notices(Reminder(id: "tt1", name: "Show"), [video(1, 3, 6, exact: false)], now: now, calendar: utc).first)
        #expect(utc.component(.hour, from: one.at) == ReminderPlan.morning)
    }

    @Test func iOSHoldsOnlySoMany() {
        let all = ReminderPlan.notices(Reminder(id: "tt1", name: "Show"), (2...90).reversed().map { video(1, $0, Double($0)) }, now: now, calendar: utc)
        let kept = ReminderPlan.nearest(all.shuffled())
        #expect(kept.count == ReminderPlan.most && kept.first?.id == "reminder|tt1|1x2")
    }

    private func come(_ app: AppModel, _ id: String) { app.comeIn(Profile(syncId: id, name: id, color: "#fff", isPrimary: false)) }
    private func soon() -> [Video] { var v = Video(); v.id = "x"; v.season = 1; v.episode = 4; v.released = ISO8601DateFormatter().string(from: .now.addingTimeInterval(86_400)); return [v] }

    @Test func permissionIsAskedForWithTheFirstReminderAndNotBefore() async {
        let app = AppModel(), box = Kept(may: nil), soon = soon()
        let ahead = RemindersAhead(app: app, box: box) { _ in soon }
        app.extras.reminders.changed = { ahead.plan() }
        come(app, UUID().uuidString)
        app.extras.reminders.turn(to: app.active)
        await ahead.settled()
        #expect(box.asks == 0 && !ahead.refused)
        app.extras.reminders.set(Reminder(id: "tt1", name: "Show"))
        await ahead.settled()
        #expect(box.asks == 1 && box.held.map(\.title) == ["Show"])
        app.extras.reminders.remove("tt1")
        await ahead.settled()
        #expect(box.held.isEmpty && box.asks == 1)
    }

    @Test func aNoIsSaid() async {
        let app = AppModel(), box = Kept(may: nil), soon = soon()
        box.answer = false
        let ahead = RemindersAhead(app: app, box: box) { _ in soon }
        come(app, UUID().uuidString)
        app.extras.reminders.turn(to: app.active)
        ahead.plan()
        await ahead.settled()
        #expect(app.desk.undo == nil)
        app.extras.reminders.set(Reminder(id: "tt1", name: "Show"))
        ahead.plan()
        await ahead.settled()
        #expect(ahead.refused && box.held.isEmpty && app.desk.undo != nil)
        box.may = true
        await ahead.returned()
        await ahead.settled()
        #expect(!ahead.refused && box.held.count == 1)
    }

    @Test func anothersNoticesAreTakenBack() async {
        let app = AppModel(), way = Way(), box = Kept(), soon = soon(), ada = UUID().uuidString
        way.app = app
        way.follow(app)
        let ahead = RemindersAhead(app: app, box: box) { _ in soon }
        app.extras.reminders.changed = { ahead.plan() }
        app.startsOver = { ahead.plan() }
        come(app, ada)
        app.extras.reminders.turn(to: app.active)
        app.extras.reminders.set(Reminder(id: "tt1", name: "Ada's show"))
        await ahead.settled()
        #expect(box.held.count == 1)
        // Only at the picker: she was the last one here.
        app.stepOut()
        await ahead.settled()
        #expect(box.held.count == 1)
        come(app, UUID().uuidString)
        app.extras.reminders.turn(to: app.active)
        await ahead.settled()
        #expect(box.held.isEmpty && app.extras.reminders.all.isEmpty)
    }

    /// Without internet nothing is known of the show, and what was planned holds.
    @Test func whatIsPlannedOutlivesAnOfflineStart() async {
        let box = Kept(), soon = soon(), who = UUID().uuidString
        func start(_ find: @escaping (Reminder) async -> [Video]?) async -> AppModel {
            let app = AppModel(), ahead = RemindersAhead(app: app, box: box, find: find)
            come(app, who)
            app.extras.reminders.turn(to: app.active)
            if app.extras.reminders.all.isEmpty { app.extras.reminders.set(Reminder(id: "tt1", name: "Show")) }
            ahead.plan()
            await ahead.settled()
            return app
        }
        _ = await start { _ in soon }
        #expect(box.held.count == 1)
        let app = await start { _ in nil }
        #expect(box.held.count == 1)
        app.extras.reminders.remove("tt1")
        await app.extras.ahead.settled()
    }

    /// Pressed at the picker, or while somebody else is in: the show opens for whose notice it is, and for nobody else.
    @Test func aNoticeOpensItsShowOnlyForItsProfile() async throws {
        let ada = UUID().uuidString, ben = UUID().uuidString, link = try #require(URL(string: SharedTitle(type: "series", id: "tt1").address))
        func pressed(of who: String?, thenIn next: String) async -> Bool {
            let app = AppModel()
            app.open(link: link, of: who)
            #expect(app.linked != nil)
            come(app, next); app.stepOut(); app.go(.main)
            for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
            app.browse = BrowseSession(profile: app.active!, profiles: [], settings: nil, descriptors: [], tmdbKey: nil, watched: [], model: app, service: "http://127.0.0.1:1", http: Held(open: true))
            app.openLinked()
            #expect(app.linked == nil)
            for _ in 0..<40 where app.pages.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
            return !app.pages.isEmpty
        }
        #expect(await pressed(of: ada, thenIn: ada))
        #expect(await !pressed(of: ada, thenIn: ben))
        // A shared link is nobody's.
        #expect(await pressed(of: nil, thenIn: ben))
    }

    /// From another device, while this phone stood at its picker.
    @Test func aDeletedProfilesNoticesAreTakenBack() async {
        let app = AppModel(), box = Kept(), soon = soon(), ada = UUID().uuidString
        let ahead = RemindersAhead(app: app, box: box) { _ in soon }
        come(app, ada)
        app.extras.reminders.turn(to: app.active)
        app.extras.reminders.set(Reminder(id: "tt1", name: "Ada's show"))
        ahead.plan()
        await ahead.settled()
        app.takeProfiles([app.active!])
        ahead.profilesChanged()
        await ahead.settled()
        #expect(box.held.count == 1)
        app.takeProfiles([Profile(syncId: "ben", name: "Ben", color: "#fff", isPrimary: true)])
        ahead.profilesChanged()
        await ahead.settled()
        #expect(box.held.isEmpty)
    }
}

/// A TMDB that is out of order until it is mended.
private actor Flaky: HTTPClient {
    private var works = false
    func mend() { works = true }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard works else { return HTTPResponse(503, "") }
        guard request.url.contains("search/movie") || request.url.contains("search/multi") else { return HTTPResponse(200, #"{"results":[]}"#) }
        return HTTPResponse(200, #"{"results":[{"id":438631,"media_type":"movie","title":"Dune","poster_path":"/d.jpg","backdrop_path":"/b.jpg","release_date":"2021-10-22","vote_average":8,"vote_count":5997,"popularity":899,"genre_ids":[28]}]}"#)
    }
}

@MainActor
struct CollectionTests {
    private func t(_ id: String) -> TitleCollection.Item { .init(ref: TitleRef(id: id, type: "movie", name: id)) }

    @Test func anEditorWritesOnceAndKeepsItsOrder() throws {
        let app = AppModel(), all = MyCollections(app.store, profile: UUID().uuidString), rows = CollectionRows(app.store)
        let draft = CollectionDraft()
        var held = draft.held
        held.items = [t("a"), t("b"), t("c")]; held.pages = [.home]
        defer { rows.purge(draft.id.uuidString.lowercased()) }
        #expect(try draft.write(held, all, rows) == tr("Untitled collection"))
        held.name = "Rainy days"
        _ = try draft.write(held, all, rows)
        #expect(all.all.count == 1 && all.all[0].name == "Rainy days" && rows.pages(with: all.all[0].id) == [.home])
        var again = CollectionDraft(all.all[0], pages: [.home])
        again.held.items.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        again.held.pages = []
        _ = try again.write(again.held, all, rows)
        #expect(all.all[0].items.map(\.id) == ["c", "a", "b"] && rows.pages(with: all.all[0].id).isEmpty)
        // Deleted elsewhere meanwhile, it isn't made again.
        try all.delete(all.all[0].id)
        #expect(throws: MyCollections.Failure.missing) { try again.write(again.held, all, rows) }
    }

    /// With no room for its row nothing is saved, and the reason given is the page's.
    @Test func aFullPageSavesNothingByHalves() throws {
        let store = MemoryStore(), all = MyCollections(store), rows = CollectionRows(store)
        var known: [String] = []
        for i in 0..<CollectionRows.most { known.append(try all.create("C\(i)")); try rows.set(known[i], on: .home, true, known: known) }
        #expect(rows.isFull(.home, for: "new", of: known) && !rows.isFull(.home, for: known[0], of: known) && !rows.isFull(.movies, for: "new", of: known))
        let new = CollectionDraft()
        var held = new.held
        held.name = "Seventh"; held.pages = [.home, .movies]
        #expect(throws: MyCollections.Failure.pageFull) { try new.write(held, all, rows) }
        #expect(all.all.count == CollectionRows.most && rows.ids(.movies, of: known + [new.id.uuidString.lowercased()]).isEmpty)
        // One there is keeps its name and its titles too.
        let other = try all.create("Other"), old = CollectionDraft(try #require(all.collection(other)), pages: [])
        held = old.held; held.name = "Changed"; held.pages = [.home]
        #expect(throws: MyCollections.Failure.pageFull) { try old.write(held, all, rows) }
        #expect(all.collection(other)?.name == "Other")
        held.pages = []
        #expect(try old.write(held, all, rows) == "Changed")
    }

    /// Its page lists, counts and plays only what no PIN holds.
    @Test func aCollectionsPageLeavesOutWhatIsHeld() {
        func title(_ id: String, _ type: String) -> TitleCollection.Item { .init(ref: TitleRef(id: id, type: type, name: id)) }
        let c = TitleCollection(id: "c", name: "Rainy days", items: [title("tt1", "movie"), title("tt2", "series"), title("kitsu:3", "series"), title("tt4", "movie")])
        #expect(c.open([]) == c)
        #expect(c.open([.movies]).titles.map(\.id) == ["tt2", "kitsu:3"])
        #expect(c.open([.movies, .anime]).titles.map(\.id) == ["tt2"])
        #expect(c.open([.movies, .shows, .anime]).items.isEmpty)
    }

    /// Its chosen pictures are files that only this key names, and go once it is gone. Signing out leaves it.
    @Test func aDeletedProfileTakesItsCollectionsAlong() async throws {
        let app = AppModel(), ada = UUID().uuidString, ben = UUID().uuidString
        for id in [ada, ben] { _ = try MyCollections(app.store, profile: id).create("Of \(id)") }
        defer { app.store.remove("harbor.collections.\(ben)") }
        app.comeIn(Profile(syncId: ada, name: "Ada", color: "#fff", isPrimary: true))
        app.stepOut()
        #expect(app.store.string("harbor.collections.\(ada)") != nil)
        await app.forget([ada])
        #expect(app.store.string("harbor.collections.\(ada)") == nil)
        #expect(MyCollections(app.store, profile: ben).all.count == 1)
    }

    /// The same words are asked again where they had no answer.
    @Test func addingTitlesTriesAgain() async throws {
        let app = AppModel(), http = Flaky()
        let b = BrowseSession(profile: Profile(syncId: UUID().uuidString, name: "Ada", color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: http)
        let finds = TitleFinds()
        await finds.look("dune", b)
        #expect(finds.state == .failed && finds.hits.isEmpty)
        await http.mend()
        await finds.look("dune", b)
        #expect(finds.state == .done && finds.hits.map(\.name) == ["Dune"])
    }

    @Test func aRowIsOfferedOnlyOnPagesTheProfileHas() {
        #expect(CollectionPages.offered([.movies, .collections]) == [.home, .movies])
        #expect(CollectionPages.offered([]) == [.home])
    }
}

struct CalendarDaysTests {
    private func release(_ day: String) -> Release? {
        Release(title: Meta(id: "tt\(day)", type: "movie", name: day), date: day, isAnime: false)
    }

    @Test func theDaysUnderTheMonth() throws {
        let all = ["2026-12-02", "2026-12-20", "2026-12-28"].compactMap(release)
        let past = ReleaseMonth(year: 2001, month: 12, releases: [])
        #expect(CalendarDays.shown(past, day: nil).isEmpty)
        let m = ReleaseMonth(year: 2026, month: 12, releases: all)
        #expect(CalendarDays.shown(m, day: "2026-12-20").map(\.date) == ["2026-12-20"])
        // Weeks that are all of the next month aren't there.
        #expect(CalendarDays.weeks(m).count % 7 == 0 && CalendarDays.weeks(m).contains { $0.date == "2026-12-31" })
        #expect(CalendarDays.weeks(ReleaseMonth(year: 2026, month: 2, releases: [])).count == 28)
    }
}
