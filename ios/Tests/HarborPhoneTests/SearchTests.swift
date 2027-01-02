import Foundation
import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

/// A network that answers nothing until it is let go.
actor Held: HTTPClient {
    private(set) var asked: [String] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var open: Bool
    private let answer: @Sendable (String) -> String

    init(open: Bool = false, _ answer: @escaping @Sendable (String) -> String = { _ in "{}" }) { self.open = open; self.answer = answer }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        asked.append(request.url)
        if !open { await withCheckedContinuation { waiting.append($0) } }
        return HTTPResponse(200, answer(request.url))
    }

    func letGo() { open = true; waiting.forEach { $0.resume() }; waiting = [] }
}

@MainActor
func until(_ what: @MainActor () async -> Bool) async throws {
    for _ in 0..<3000 { if await what() { return }; try await Task.sleep(for: .milliseconds(10)) }
}

@MainActor
struct ProfileChangeTests {
    private func session(_ app: AppModel, _ id: String, _ http: any HTTPClient) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: id, name: id, color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: http)
    }

    @Test func aSearchUnderWayOutlivesItsProfile() async throws {
        let app = AppModel(), http = Held(), mark = UUID().uuidString
        var s: BrowseSession? = session(app, "ada-\(mark)", http)
        weak let gone = s
        let search = s!.search
        search.text = "dune"
        search.remember()
        try await until { await !http.asked.isEmpty }
        s = nil
        try await until { gone == nil }
        #expect(gone == nil)
        // The page still stands there while the next one comes in.
        search.text = "dune part"
        search.text = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"
        search.links.play()
        search.text = "dune"
        search.retry()
        await http.letGo()
        try await Task.sleep(for: .milliseconds(300))
        let next = session(app, "bea-\(mark)", http)
        #expect(next.search.text.isEmpty && next.search.recent.isEmpty && next.search.groups.isEmpty)
        #expect(session(app, "ada-\(mark)", http).search.recent == ["dune"])
    }

    @Test func aCalendarUnderWayKeepsItsSessionUntilItIsDone() async throws {
        let app = AppModel(), http = Held()
        var s: BrowseSession? = session(app, "ada-\(UUID().uuidString)", http)
        weak let gone = s
        let calendar = s!.calendar
        calendar.source = .all
        let load = Task { await calendar.load() }
        try await until { await !http.asked.isEmpty }
        s = nil
        #expect(gone != nil)
        await http.letGo()
        await load.value
        try await until { gone == nil }
        #expect(gone == nil)
        calendar.onlySaved = true
        calendar.go(1)
        await calendar.load()
        #expect(calendar.shown.isEmpty && !calendar.isNow)
    }
}

/// The page itself, with what was found on it.
@MainActor
struct SearchRowsTests {
    /// iOS goes on counting a heading that was held at the top when it went, and blurs the page down to where it was:
    /// after Cancel nothing of the page could be read.
    @Test func noHeadingIsHeldAtTheTop() async throws {
        let app = AppModel(store: MemoryStore(), secrets: MemoryStore())
        let http = Held(open: true) { url in
            guard url.contains("/search/multi") else { return "{}" }
            let all = (1...6).map { #"{"id":\#($0),"media_type":"movie","title":"Dune \#($0)","poster_path":"/\#($0).jpg","popularity":9,"vote_count":900,"release_date":"2020-01-01"}"# }
            return #"{"results":[\#(all.joined(separator: ","))]}"#
        }
        let me = Profile(syncId: "r_\(UUID().uuidString)", name: "Me", color: "#fff", isPrimary: true)
        let session = BrowseSession(profile: me, profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: http)
        app.browse = session
        let host = UIHostingController(rootView: SearchPage().environment(app)), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; app.browse = nil }
        func list(_ v: UIView) -> UICollectionView? { v as? UICollectionView ?? v.subviews.lazy.compactMap(list).first }
        func rows() -> Int { list(host.view).map { l in (0..<l.numberOfSections).reduce(0) { $0 + l.numberOfItems(inSection: $1) } } ?? 0 }
        func held() -> Int { list(host.view)?.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader).count ?? 0 }

        session.search.text = "dune"
        try await until { host.view.layoutIfNeeded(); return session.search.top != nil && rows() >= 5 }
        // The best match and four films, each part under its heading.
        #expect(rows() == 7)
        #expect(held() == 0)
    }
}

@MainActor
struct SearchListTests {
    private func t(_ id: String, _ type: String = "movie") -> TitleRef { TitleRef(id: id, type: type, name: id) }
    private func group(_ k: SearchModel.Kind, _ id: String, _ items: [TitleRef]) -> SearchModel.Group { .init(kind: k, id: id, title: id, items: items) }

    private var found: SearchFound {
        SearchFound(top: t("m1"), people: [PersonRef(number: 1, name: "Ada", photo: nil)], groups: [
            group(.movies, "movies", (1...9).map { t("m\($0)") }), group(.shows, "shows", [t("s1", "series"), t("s2", "series")]), group(.anime, "anime", [t("kitsu:1", "series")]),
            group(.addon("x"), "addon-x", [t("x1"), t("x2", "series"), t("x3", "tv"), t("x4", "channel"), t("x5", "events")]),
        ], sagas: [Saga(id: 7, name: "Dune Collection")])
    }

    @Test func oneListInItsOrder() {
        let l = SearchList(found, scope: .all)
        #expect(l.best == .title(t("m1")))
        #expect(l.parts.map(\.id) == ["movies", "shows", "anime", "people", "collections", "addon-x"])
        // The best match isn't there twice, and a long part is cut.
        #expect(l.parts[0].items.map(\.id) == ["m2", "m3", "m4", "m5"] && l.parts[0].more)
        #expect(!l.parts[1].more)
    }

    @Test func liveAndSportsNeverStandInIt() {
        let ids = SearchScope.allCases.flatMap { SearchList(found, scope: $0).parts.flatMap(\.items).map(\.id) }
        #expect(!ids.contains("x3") && !ids.contains("x4") && !ids.contains("x5"))
        #expect(ids.contains("x1") && ids.contains("x2"))
        let sports = SearchFound(groups: [group(.sports, "sports", [t("e1")])])
        #expect(SearchList(sports, scope: .all).isEmpty)
    }

    @Test func aScopeHasAllOfItsKind() {
        let films = SearchList(found, scope: .movies)
        #expect(films.best == nil && films.parts.count == 1)
        #expect(films.parts[0].items.map(\.id) == (1...9).map { "m\($0)" } + ["x1"] && !films.parts[0].more)
        #expect(SearchList(found, scope: .shows).parts[0].items.map(\.id) == ["s1", "s2", "kitsu:1", "x2"])
        #expect(SearchList(found, scope: .people).parts[0].items == [.person(PersonRef(number: 1, name: "Ada", photo: nil))])
        #expect(SearchList(SearchFound(), scope: .shows).isEmpty)
    }

    @Test func whatALockHoldsIsNotFound() {
        let l = SearchList(found, scope: .all, locked: [.movies, .anime])
        #expect(l.best == nil && l.parts.map(\.id) == ["shows", "people", "addon-x"])
        #expect(l.parts.last?.items.map(\.id) == ["x2"])
        #expect(SearchList(found, scope: .movies, locked: [.movies]).isEmpty)
    }

    /// A film series is films, and one's own collection shows only what isn't held.
    @Test func aCollectionShowsNothingThatIsHeld() {
        func own(_ id: String, _ items: [TitleRef]) -> TitleCollection { TitleCollection(id: id, name: id, items: items.map { .init(id: $0.id, type: $0.type, name: $0.name) }) }
        var f = found
        f.own = [own("films", [t("m1"), t("m2")]), own("both", [t("m1"), t("s1", "series")]), own("empty", [])]
        func shown(_ locked: Set<Place>) -> [SearchList.Item] { SearchList(f, scope: .all, locked: locked).parts.first { $0.id == "collections" }?.items ?? [] }
        #expect(shown([]).count == 4)
        let left = shown([.movies])
        #expect(left == [.own(own("both", [t("s1", "series")])), .own(own("empty", []))])
        #expect(shown([.shows]).count == 4)
    }

    @Test func thePersonWhoseNameWasTypedIsTheBestMatch() {
        var f = found
        f.person = f.people[0]
        let l = SearchList(f, scope: .all)
        #expect(l.best == .person(f.people[0]) && !l.parts.contains { $0.id == "people" })
    }

    @Test func scopesFollowThePlacesAProfileHas() {
        #expect(SearchScope.offered([.home, .movies, .shows, .anime, .collections], kid: false, people: true) == SearchScope.allCases)
        #expect(SearchScope.offered([.home, .shows], kid: false, people: false) == [.all, .shows])
        #expect(SearchScope.offered([.kids], kid: true, people: true) == [.all, .movies, .shows])
    }

    /// Looked for while the PIN has lifted the locks, it could be read once they hold again.
    @Test func whatIsLookedForBehindALockIsNotWrittenDown() {
        let app = AppModel(), id = UUID().uuidString
        app.comeIn(Profile(syncId: id, name: "Ada", color: "#fff", isPrimary: true, lockedTabs: ["movies"]))
        #expect(app.keepsSearches && app.heldPlaces.isEmpty)
        _ = app.pins.set(id, "2468")
        #expect(app.keepsSearches && app.heldPlaces.contains(.movies))
        app.center.unlocked = id
        #expect(!app.keepsSearches && app.heldPlaces.isEmpty)
    }

    @Test func recentSearchesAreAProfilesOwnAndCanBeForgotten() {
        let app = AppModel(), mark = UUID().uuidString
        func search(_ who: String, kid: Bool = false) -> SearchModel {
            SearchModel(BrowseSession(profile: Profile(syncId: "\(who)-\(mark)", name: who, color: "#fff", isPrimary: true, kid: kid, age: kid ? 7 : nil), profiles: [], settings: nil, descriptors: [], tmdbKey: nil,
                                      watched: [], model: app, service: "http://127.0.0.1:1", http: Held(open: true)), whole: true)
        }
        let ada = search("ada")
        for q in ["dune", "arrival", "https://host.example/films/secret-key/film.mp4"] { ada.text = q; ada.remember() }
        #expect(ada.recent == ["arrival", "dune"])
        #expect(search("bea").recent.isEmpty && search("ada").recent == ["arrival", "dune"])
        ada.forget("arrival")
        #expect(search("ada").recent == ["dune"])
        ada.forget(nil)
        #expect(ada.recent.isEmpty && search("ada").recent.isEmpty)
    }

    /// A child's is no whole search: a pasted link is words like any others, and nothing of it plays.
    @Test @MainActor func aChildsFieldOpensNoLinks() {
        let app = AppModel()
        let s = BrowseSession(profile: Profile(syncId: UUID().uuidString, name: "Mia", color: "#fff", isPrimary: false, kid: true, age: 7), profiles: [], settings: nil, descriptors: [], tmdbKey: nil,
                              watched: [], model: app, service: "http://127.0.0.1:1", http: Held(open: true))
        s.search.text = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"
        #expect(s.search.links.link == nil)
    }
}
