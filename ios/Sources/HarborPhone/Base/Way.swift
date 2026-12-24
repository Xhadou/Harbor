import HarborKit
import SwiftUI

enum PhoneTab: String, CaseIterable { case home, discover, library, search }

/// One page on a tab's way: a page of the shared model, or one of its places that isn't a tab of its own.
struct Step: Hashable, Identifiable {
    enum What: Hashable { case page(Page), place(Place) }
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
    @ObservationIgnored private var from: String?
    @ObservationIgnored private let door: SettingsWay
    @ObservationIgnored private let forgets: @MainActor () async -> Void

    init(door: SettingsWay = .shared, forgets: @escaping @MainActor () async -> Void = { await SignInPages.shared.forget() }) { self.door = door; self.forgets = forgets }

    struct SettingsOpening: Identifiable, Equatable { let id = UUID(); var page: String? }

    func follow(_ app: AppModel) {
        startOver()
        app.startsOver = { [weak self] in self?.startOver() }
        app.aside = { [weak self] in self?.take($0) ?? false }
        app.turnsTo = { [weak self] in self?.turn(to: $0) }
    }

    /// Home, with nothing open: what one profile had open is never another's.
    func startOver() {
        tab = .home; steps = [:]; settings = nil; from = nil
        door.startOver()
        app?.extras.addons.sheet = nil
        app?.desk.close()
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

    @ObservationIgnored weak var app: AppModel?

    /// True: the page is taken. Sources lie over the page as a sheet, which the model keeps itself.
    private func take(_ page: Page) -> Bool {
        defer { from = nil }
        switch page {
        case .sources: return false
        case .search: tab = .search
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
        settings = nil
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
