import HarborKit
import SwiftUI

enum PhoneTab: String, CaseIterable { case home, discover, library, search }

/// One page on a tab's way: a page of the shared model, or one of its places that isn't a tab of its own.
struct Step: Hashable, Identifiable {
    enum What: Hashable { case page(Page), place(Place), list(LibraryTab) }
    let id = UUID()
    let what: What
    /// The card it grew out of (`growsPage`).
    var from: String?
}

/// Where in the app someone is: the tab, and how far each tab was gone into. The shared model asks for pages
/// (`AppModel.open`) and places (`backToPlace`); this is where they go.
@MainActor
@Observable
final class Way {
    static let shared = Way()
    var tab = PhoneTab.home
    var steps: [PhoneTab: [Step]] = [:]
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
        tab = .home; steps = [:]; settings = nil; editing = nil; from = nil
        door.startOver()
        app?.extras.addons.sheet = nil
        app?.desk.close()
        app?.trailer = nil
        TrailerStage.shared.forget()
        // Nor is who was signed in on the pages of Trakt, Stremio and the others.
        Task { [forgets] in await forgets() }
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
        default: settings = nil; steps[tab, default: []].append(Step(what: .page(page), from: from))
        }
        return true
    }

    private func turn(to place: Place) {
        settings = nil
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

    /// The way back, from a page that closes itself.
    func back() { if steps[tab]?.isEmpty == false { steps[tab]?.removeLast() } }
}
