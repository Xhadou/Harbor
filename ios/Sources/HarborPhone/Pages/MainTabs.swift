import HarborKit
import SwiftUI

/// The four tabs, each with its own way (`Way`), and what lies over them: sources and Settings.
struct MainTabs: View {
    @Environment(AppModel.self) private var app
    @State private var way = Way.shared
    /// The film whose page is up. One in the small window has none, and runs on: only the player ends it.
    @State private var film: PlaybackRequest?
    @Environment(\.scenePhase) private var phase
    @State private var after = AfterFilm()

    var body: some View {
        let places = Set(app.places)
        TabView(selection: Binding { way.tab } set: { way.press($0, shrunk: BarDesk.shared.shrunk); BarDesk.shared.opens() }) {
            Tab(value: PhoneTab.home) { TabPage(tab: .home) { HomePage() } } label: { Label { Text(tr("nav.home")) } icon: { TabMarks.home } }
            if places.contains(.discover) { Tab(value: PhoneTab.discover) { TabPage(tab: .discover) { DiscoverPage() } } label: { Label { Text(tr("nav.discover")) } icon: { TabMarks.discover } } }
            if places.contains(.library) { Tab(value: PhoneTab.library) { TabPage(tab: .library) { LibraryPage() } } label: { Label { Text(tr("Library")) } icon: { TabMarks.library } } }
            Tab(value: PhoneTab.search, role: .search) { TabPage(tab: .search) { SearchPage() } } label: { Label { Text(tr("Search")) } icon: { TabMarks.search } }
        }
        .tabBarMinimizeBehavior(BarDesk.shared.holds ? .never : .onScrollDown)
        .onChange(of: way.tab) { BarDesk.shared.opens() }
        .onChange(of: app.heldPlaces) { _, held in way.leave(held) }
        .says(app, above: 64)
        .sensoryFeedback(.impact(weight: .light), trigger: app.extras.downloads.asked)
        .sheet(item: sources) { r in SourcesSheet(request: r.request).environment(app).says(app) }
        .modifier(SettingsLayer(app: app))
        .modifier(ShowsRecoveryKey(app: app, when: SettingsWay.front(app) == nil && film == nil && app.pages.last?.isSources != true))
        .sheet(item: $way.editing) { CollectionEditor(draft: $0).environment(app).says(app) }
        .fullScreenCover(isPresented: Binding { film != nil } set: { _ in }) {
            if let film { PlayerPage(request: film, leaves: !app.playerCovers) { still { self.film = nil } }.environment(app) }
        }
        .onChange(of: phase) { _, now in if now == .active { Task { await app.extras.ahead.returned() } } }
        .task(id: film == nil) { await after.follow(film: film != nil) }
        .onChange(of: app.playerCovers ? app.playback : nil, initial: true) { _, r in if let r { still { film = r } } }
    }

    /// The page comes and goes in its own way.
    private func still(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }

    /// The model lays the sources over its pages; that is the only one of them it keeps itself here.
    private var sources: Binding<OpenSources?> {
        Binding {
            // After a film they wait a moment: coming up as its page goes, they filled the screen, with nothing to close them.
            guard film == nil, after.rests, !app.playerCovers, let top = app.pages.last, case .sources(let r) = top.page else { return nil }
            return OpenSources(id: top.id, request: r)
        } set: { if $0 == nil, !app.playerCovers, app.pages.last?.isSources == true { app.back() } }
    }

    private struct OpenSources: Identifiable { let id: UUID; let request: SourcesRequest }
}

/// Whether the page a film came out of has stood again for a moment.
@MainActor @Observable
final class AfterFilm {
    private(set) var rests = true

    /// Told as the film comes and as it goes; ended where another one comes before that moment is over.
    func follow(film: Bool) async {
        if film { rests = false } else if !rests, (try? await Task.sleep(for: .milliseconds(450))) != nil { rests = true }
    }
}

/// A tab's first page and what was opened from there.
struct TabPage<First: View>: View {
    let tab: PhoneTab
    @ViewBuilder let first: () -> First
    @State private var way = Way.shared
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: Binding { way.steps[tab] ?? [] } set: { way.steps[tab] = $0 }) {
            first().modifier(MovesBar(tab: tab)).toolbar { ToolbarItem(placement: .topBarTrailing) { MeButton() }.sharedBackgroundVisibility(.hidden) }
                .navigationDestination(for: Step.self) { s in
                    StepPage(step: s).modifier(MovesBar(tab: tab, step: s)).modifier(GrowsOut(from: s.from, zoom: zoom))
                }
        }
        .environment(\.zoom, zoom)
    }
}

private struct GrowsOut: ViewModifier {
    let from: String?
    let zoom: Namespace.ID
    func body(content: Content) -> some View {
        if let from { content.navigationTransition(.zoom(sourceID: from, in: zoom)) } else { content }
    }
}

/// The page a step stands for.
struct StepPage: View {
    let step: Step

    var body: some View {
        switch step.what {
        case .page(let p): page(p)
        case .place(let p): place(p)
        case .list(let t): EntryList(tab: t)
        case .kind(let k): KindPage(list: k)
        }
    }

    @ViewBuilder private func page(_ p: Page) -> some View {
        switch p {
        case .title(let t): TitlePage(title: t)
        case .episode: EpisodeView(page: p)
        case .list(let l): GridPage(list: l)
        case .person(let p): PersonView(person: p)
        case .people: PeoplePage()
        case .saga(let s): SagaPage(saga: s)
        case .collection(let id): CollectionPage(id: id)
        case .addonCollection(let t): AddonCollectionPage(title: t)
        case .curated(let n): CuratedPage(name: n)
        case .award(let a): AwardPage(award: a)
        case .brands(let k): BrandsPage(kind: k)
        case .service(let s): ServicePage(service: s)
        case .folder(let r, let f): FolderPage(row: r, folder: f, list: nil)
        case .folderList(let r, let f, let l): FolderPage(row: r, folder: f, list: l)
        case .addon(let a): StopPage(stop: .listed(a))
        case .addonOrder: StopPage(stop: .addonOrder)
        // The Mac's alone, or the second round's: nothing on the phone opens them. Sources, search and the editor aren't steps (`Way`).
        case .sources, .search, .editCollection, .queue, .facts, .stats, .sports, .group, .groupList, .profile, .editProfile: EmptyView()
        }
    }

    @ViewBuilder private func place(_ p: Place) -> some View {
        switch p {
        case .movies, .shows, .anime, .kids: FeedPage(place: p)
        case .catalogs: CataloguesPage()
        case .collections: CollectionsPage()
        case .downloads: DownloadsPage()
        case .calendar: CalendarPage()
        case .home, .discover, .library, .addons, .live, .sports, .vod: EmptyView()
        }
    }
}

/// The profile that is on: Settings, and who is watching. A child has only the way out.
struct MeButton: View {
    @Environment(AppModel.self) private var app
    /// The bar keeps ten points free around it: out to where everything on the page ends.
    private var out: CGFloat { PageNames.beyond - 10 }
    var body: some View {
        if let p = app.active {
            if p.kid {
                Menu { Button(tr("Switch profile"), systemImage: "arrow.left.arrow.right") { app.switchProfile() } } label: { Face(profile: p, size: 34).padding(.trailing, out) }.accessibilityLabel(p.name)
            } else {
                Button { Way.shared.settings = .init() } label: { Face(profile: p, size: 34).padding(.trailing, out) }.accessibilityLabel("\(tr("nav.settings")): \(p.name)")
            }
        }
    }
}

// UITabBar needs template images. Render each vector once at the tab bar's point size.
@MainActor
private enum TabMarks {
    static let home = image("home", fallback: "house.fill")
    static let discover = image("discover", fallback: "safari.fill")
    static let library = image("library", fallback: "square.stack.fill")
    static let search = image("search", fallback: "magnifyingglass")

    private static func image(_ name: String, fallback: String) -> Image {
        guard let path = navigationPaths[name] else { return Image(systemName: fallback) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: 26.0 / 24, y: 26.0 / 24)
            context.setLineWidth(1.7)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(path.cgPath)
            context.strokePath()
        }
        return Image(uiImage: image.withRenderingMode(.alwaysTemplate))
    }
}
