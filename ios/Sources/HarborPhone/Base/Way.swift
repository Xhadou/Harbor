import HarborKit
import SwiftUI

enum PhoneTab: String, CaseIterable { case home, discover, library, search }

/// One page on a tab's way: a page of the shared model, or one of its places that isn't a tab of its own.
struct Step: Hashable, Identifiable {
    enum What: Hashable { case page(Page), place(Place), list(LibraryTab), kind(KindList) }
    let id = UUID()
    let what: What
    /// The card it grew out of (`growsPage`).
    var from: String?
    /// The swipeable cards it was pulled up from, which are there again when it is left.
    var deck: CardDeck?

    /// The place it is a page of, where it is one's.
    var place: Place? {
        switch what {
        case .place(let p), .page(.list(.row(let p, _, _))): p
        // A series is films.
        case .page(.saga): .movies
        default: nil
        }
    }
}

/// What a press on Search in the bar does.
enum SearchPress {
    /// Its page as it was left, with the kinds there are to look through.
    case page
    /// Its field, with the keyboard up.
    case field

    /// Whoever scrolled down and goes for the glass wants to type; so does whoever presses it on its own page.
    static func of(from tab: PhoneTab, deep: Bool, shrunk: Bool) -> SearchPress { shrunk || (tab == .search && !deep) ? .field : .page }
}

/// Where in the app someone is: the tab, and how far each tab was gone into. The shared model asks for pages
/// (`AppModel.open`) and places (`backToPlace`); this is where they go.
@MainActor
@Observable
final class Way {
    static let shared = Way()
    var tab = PhoneTab.home
    var steps: [PhoneTab: [Step]] = [:] { didSet { dealsAgain(oldValue) } }
    /// Swipeable cards, over whatever tab is open.
    var deck: CardDeck?
    /// Where their titles come from.
    @ObservationIgnored private(set) var deckSource: DeckSource?
    /// The cards the page that is about to open is pulled up from.
    @ObservationIgnored private var pulled: CardDeck?
    /// Search is to put the caret in its field; it does so and takes this back.
    var wantsKeys = false
    /// Settings, over whatever is open, and the page to begin on.
    var settings: SettingsOpening?
    /// A collection being made or changed, over whatever is open.
    var editing: CollectionDraft?
    @ObservationIgnored private var from: String?
    @ObservationIgnored private let door: SettingsWay
    @ObservationIgnored private let forgets: @MainActor () async -> Void

    init(door: SettingsWay = .shared, forgets: @escaping @MainActor () async -> Void = { await SignInPages.shared.forget() }) { self.door = door; self.forgets = forgets }

    struct SettingsOpening: Identifiable, Equatable { let id = UUID(); var page: String? }

    func follow(_ app: AppModel) {
        startOver()
        app.childrenSearch = true
        app.startsOver = { [weak self, weak app] in
            self?.startOver()
            // What the last profile is to be told is planned with iOS, and goes with it.
            app?.extras.ahead.plan()
        }
        app.aside = { [weak self] in self?.take($0) ?? false }
        app.turnsTo = { [weak self] in self?.turn(to: $0) }
    }

    /// Home, with nothing open: what one profile had open is never another's.
    func startOver() {
        tab = .home; steps = [:]; wantsKeys = false; settings = nil; editing = nil; from = nil; deck = nil; deckSource = nil; pulled = nil
        door.startOver()
        app?.extras.addons.sheet = nil
        app?.desk.close()
        app?.trailer = nil
        TrailerStage.shared.forget()
        // Nor is who was signed in on the pages of Trakt, Stremio and the others.
        Task { [forgets] in await forgets() }
    }

    /// A tab in the bar was pressed, the one that is open or another. `shrunk`: only its symbol and Search's were there.
    func press(_ next: PhoneTab, shrunk: Bool) {
        guard next == .search else { tab = next; return }
        let press = SearchPress.of(from: tab, deep: steps[.search]?.isEmpty == false, shrunk: shrunk)
        tab = .search
        if press == .field { steps[.search] = []; wantsKeys = true }
    }

    /// A title's page out of the card it was pressed on. A child's may have to be asked about first.
    func open(_ title: TitleRef, from card: String?) {
        from = card
        app?.open(title)
    }

    func open(_ page: Page, from card: String?) {
        from = card
        app?.open(page)
    }

    /// The page the model is about to open grows out of this card.
    func next(from card: String?) { from = card }

    /// One of the model's places, inside the tab that is open.
    func open(_ place: Place, from card: String? = nil) { steps[tab, default: []].append(Step(what: .place(place), from: card)) }

    /// My Library's own lists: what was saved, and what was watched.
    func open(_ list: LibraryTab) { steps[tab, default: []].append(Step(what: .list(list))) }

    /// One of search's own lists.
    func open(_ list: KindList, from card: String?) { steps[tab, default: []].append(Step(what: .kind(list), from: card)) }

    /// The page on top turns out to be another. False where something else is on top by now.
    func turn(_ page: Page, into next: Page) -> Bool {
        guard let i = steps[tab]?.indices.last, steps[tab]?[i].what == .page(page) else { return false }
        steps[tab]?[i] = Step(what: .page(next), from: steps[tab]?[i].from)
        return true
    }

    /// Back from this page, where it is the one that is open.
    func leave(_ page: Page) { if steps[tab]?.last?.what == .page(page) { back() } }

    @ObservationIgnored weak var app: AppModel?

    /// True: the page is taken. Sources lie over the page as a sheet, which the model keeps itself.
    private func take(_ page: Page) -> Bool {
        defer { from = nil }
        switch page {
        case .sources: return false
        case .search: tab = .search
        case .editCollection(let d): editing = d
        default: settings = nil; steps[tab, default: []].append(Step(what: .page(page), from: from, deck: pulled))
        }
        return true
    }

    // MARK: Swipeable cards

    /// A child's tap opens the page, as it did.
    var mayDeal: Bool { app?.active?.kid != true && app?.browse?.isKid != true }

    func deals(_ source: DeckSource, at id: String) {
        guard mayDeal, let d = CardDeck(titles: source.titles(), at: id, row: source.row) else { return }
        deckSource = source
        deck = d
    }

    /// The card in the middle, as its full page.
    func pullUp(_ title: TitleRef) {
        pulled = deck
        app?.open(title)
        pulled = nil
    }

    private func dealsAgain(_ old: [PhoneTab: [Step]]) {
        guard deck == nil, let gone = old[tab]?.first(where: { s in s.deck != nil && steps[tab]?.contains(s) != true }) else { return }
        deck = gone.deck
    }

    private func turn(to place: Place) {
        settings = nil; deck = nil
        switch place {
        case .home: tab = .home; steps[.home] = []
        case .discover: tab = .discover; steps[.discover] = []
        case .movies, .shows, .anime, .kids, .catalogs: tab = .discover; steps[.discover] = [Step(what: .place(place))]
        case .library: tab = .library; steps[.library] = []
        case .collections, .downloads, .calendar: tab = .library; steps[.library] = [Step(what: .place(place))]
        case .addons: settings = SettingsOpening(page: "addons")
        case .live, .sports, .vod: break
        }
    }

    /// Whatever lies over the tabs goes: a film's page can't come up while a sheet is there.
    func closeSheets() async {
        settings = nil; editing = nil
        if app?.pages.last?.isSources == true { app?.back() }
        func sheet() -> UIViewController? { System.window?.rootViewController?.presentedViewController }
        for i in 0..<60 {
            guard let s = sheet() else { return }
            // One that a page put up itself.
            if i == 10, !s.isBeingDismissed { s.presentingViewController?.dismiss(animated: true) }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// What a PIN holds from now on is left, with all that was opened from there.
    func leave(_ held: Set<Place>) {
        for (tab, way) in steps { if let i = way.firstIndex(where: { $0.place.map(held.contains) == true }) { steps[tab] = Array(way[..<i]) } }
        if deck?.titles.contains(where: { $0.held(by: held) }) == true { deck = nil }
        // Nor are they brought back by a page that is left later.
        for (tab, way) in steps where way.contains(where: { $0.deck?.titles.contains { $0.held(by: held) } == true }) {
            steps[tab] = way.map { var s = $0; if s.deck?.titles.contains(where: { $0.held(by: held) }) == true { s.deck = nil }; return s }
        }
    }

    /// The way back, from a page that closes itself.
    func back() { if steps[tab]?.isEmpty == false { steps[tab]?.removeLast() } }
}
