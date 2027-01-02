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
    @State private var editing = false
    @State private var keyboard = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var phoneBar: Bool { UIDevice.current.userInterfaceIdiom == .phone && !voiceOver }
    private var barShows: Bool { phoneBar && !editing && !keyboard }

    var body: some View {
        let places = Set(app.places)
        TabView(selection: Binding { way.tab } set: { way.press($0, shrunk: BarDesk.shared.shrunk); BarDesk.shared.opens() }) {
            Tab(value: PhoneTab.home) { TabPage(tab: .home) { HomePage() } } label: { Label { Text(tr("nav.home")) } icon: { TabMarks.home } }
            if places.contains(.discover) { Tab(value: PhoneTab.discover) { TabPage(tab: .discover) { DiscoverPage() } } label: { Label { Text(tr("nav.discover")) } icon: { TabMarks.discover } } }
            if places.contains(.library) { Tab(value: PhoneTab.library) { TabPage(tab: .library) { LibraryPage() } } label: { Label { Text(tr("Library")) } icon: { TabMarks.library } } }
            Tab(value: PhoneTab.search, role: .search) { TabPage(tab: .search) { SearchPage() } } label: { Label { Text(tr("Search")) } icon: { TabMarks.search } }
        }
        .tabBarMinimizeBehavior(.never)
        // The room it takes is made by each page (`ClearsBar`): what is set here never reaches them.
        .environment(\.barShows, barShows)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if barShows {
                PhoneBar(tabs: [.home] + (places.contains(.discover) ? [.discover] : []) + (places.contains(.library) ? [.library] : []))
                    .padding(.horizontal, 20).padding(.bottom, PhoneBar.drop(over: System.window?.safeAreaInsets.bottom ?? 34))
            }
        }
        // No fade on the way in: it begins as the very picture it grows out of, and a faded one shows the page's words through it.
        // One that is simply there again, back from a page, does fade in.
        .overlay { if let deck = way.deck { CardDeckPage(deck: deck).transition(deck.full ? .opacity : .identity) } }
        .animation(Motion.quick, value: way.deck == nil)
        .onPreferenceChange(HidePhoneBar.self) { editing = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
        .onAppear { BarDesk.shared.opens() }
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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        NavigationStack(path: Binding { way.steps[tab] ?? [] } set: { way.went($0, in: tab) }) {
            first().modifier(ClearsBar()).modifier(MovesBar(tab: tab)).toolbar { ToolbarItem(placement: .topBarTrailing) { MeButton() }.sharedBackgroundVisibility(.hidden) }
                .navigationDestination(for: Step.self) { s in
                    StepPage(step: s).modifier(ClearsBar()).modifier(MovesBar(tab: tab, step: s)).modifier(GrowsOut(from: s.from, zoom: zoom))
                }
        }
        .toolbarVisibility(UIDevice.current.userInterfaceIdiom == .phone && !voiceOver ? .hidden : .automatic, for: .tabBar)
        .environment(\.zoom, zoom)
    }
}

/// Room under a page for the bar, so its last row can be scrolled out from under it.
private struct ClearsBar: ViewModifier {
    @Environment(\.barShows) private var shows
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if shows { Color.clear.frame(height: PhoneBar.room(over: System.window?.safeAreaInsets.bottom ?? 34)).allowsHitTesting(false) }
        }
    }
}

extension EnvironmentValues {
    @Entry var barShows = false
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

/// How much of the page shows through the bar, as the person likes it: 0 lets the most through, 1 reads best.
/// It is this phone's own, not a profile's.
enum BarGlass {
    static let key = "phone.barTint", usual = 0.25

    /// A shade also at the clear end: white words have to be read over a white picture, too.
    static func shade(_ tint: Double) -> Double { 0.06 + 0.5 * min(max(tint, 0), 1) }
}

extension View {
    /// The bar's glass. The frost goes behind it (`frosted`), so that it comes in by degrees: the system's glass has only two.
    func barGlass(_ tint: Double) -> some View { glassEffect(.clear.tint(.black.opacity(BarGlass.shade(tint))), in: .capsule) }

    func frosted(_ tint: Double, in shape: some Shape) -> some View {
        background { shape.fill(.ultraThinMaterial).opacity(min(max(tint, 0), 1)).allowsHitTesting(false) }
    }
}

/// The bar's frost, in one piece so that no seam shows where its two glasses meet: the tabs' part from the start,
/// the whole width while they are open, and Search's circle at the end.
struct BarFrost: Shape {
    var tabs: CGFloat, height: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(tabs, height) }
        set { tabs = newValue.first; height = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        func capsule(_ x: CGFloat, _ wide: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x, y: rect.midY - height / 2, width: wide, height: height), cornerRadius: height / 2, style: .continuous)
        }
        return capsule(rect.minX, tabs).union(capsule(rect.maxX - height, height))
    }
}

/// The slider, under a bar over a picture that shows what it does.
struct BarGlassPicker: View {
    @AppStorage(BarGlass.key) private var tint = BarGlass.usual

    var body: some View {
        VStack(spacing: 16) {
            picture.overlay(alignment: .bottom) {
                HStack(spacing: 0) {
                    ForEach(Array([TabMarks.home, TabMarks.discover, TabMarks.library, TabMarks.search].enumerated()), id: \.offset) { _, mark in
                        mark.renderingMode(.template).resizable().frame(width: 20, height: 20).frame(maxWidth: .infinity)
                    }
                }
                .foregroundStyle(.white).frame(height: 48).barGlass(tint).frosted(tint, in: Capsule()).padding(14)
            }
            .frame(height: 170).clipShape(.rect(cornerRadius: 16)).accessibilityHidden(true)
            Slider(value: $tint, in: 0...1) { Text(tr("Bottom bar")) } minimumValueLabel: {
                Image(systemName: "square.on.square").accessibilityLabel(tr("Clear glass"))
            } maximumValueLabel: {
                Image(systemName: "square.fill.on.square.fill").accessibilityLabel(tr("Tinted glass"))
            }
        }
        .padding(.vertical, 6)
    }

    /// Words and bright shapes on dark: what the glass does to them is what is being chosen.
    private var picture: some View {
        ZStack {
            LinearGradient(colors: [Color(css: "#1e3a8a"), Color(css: "#9d174d"), Color(css: "#f59e0b")], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 8) {
                Text(verbatim: "Loaf").font(.system(size: 46, weight: .heavy))
                ForEach(0..<6, id: \.self) { i in Capsule().fill(.white.opacity(i % 2 == 0 ? 0.85 : 0.35)).frame(height: 5).padding(.horizontal, i % 2 == 0 ? 18 : 40) }
            }
            .foregroundStyle(.white).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
        }
    }
}

/// The system minimize policy has no duration control. Keep both pieces of glass and
/// every tab mounted so a direction change continues from the current presentation.
struct PhoneBar: View {
    let tabs: [PhoneTab]
    @State private var way = Way.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    /// Where the finger is along the bar while it slides over it. Let go of, or taken away by the system, it is nil again.
    @GestureState private var finger: CGFloat?

    /// All of them as they stand from the left on the screen, which a language read from the right turns round.
    private func across(_ direction: LayoutDirection) -> [PhoneTab] { direction == .leftToRight ? tabs + [.search] : (tabs + [.search]).reversed() }
    @Environment(\.layoutDirection) private var direction
    @AppStorage(BarGlass.key) private var tint = BarGlass.usual

    /// The room to leave under it, from the safe area's foot. Where there is a home indicator it reaches down beside it,
    /// as low as other apps' bars stand: 23 from the screen's edge.
    static func drop(over safe: CGFloat) -> CGFloat { safe > 0 ? 23 - safe : 8 }
    /// What it covers above the safe area's foot.
    static func room(over safe: CGFloat) -> CGFloat { 60 + drop(over: safe) }

    /// Which of `count` the finger is on; past either end it is the last one there.
    static func under(_ x: CGFloat, slot: CGFloat, count: Int) -> Int { min(max(Int((x / slot).rounded(.down)), 0), count - 1) }

    var body: some View {
        let small = BarDesk.shared.shrunk
        let leading = tabs.contains(way.tab) ? way.tab : PhoneTab.home
        GeometryReader { g in
            let slot = g.size.width / CGFloat(tabs.count + 1)
            let width: CGFloat = small ? 48 : slot
            let height: CGFloat = small ? 48 : 60
            // Overlap the round ends by more than a diameter so the expanded glass has straight edges.
            // Keep the overlap outside the buttons so Search retains its own hit area.
            let overlap: CGFloat = small ? 0 : height * 1.5
            let order = across(direction), frame = g.frame(in: .global)
            let on = finger.map { order[Self.under($0 - frame.minX, slot: slot, count: order.count)] }
            GlassEffectContainer(spacing: 54) {
                HStack(spacing: 0) {
                    HStack(spacing: small ? -width : 0) {
                        ForEach(tabs, id: \.self) { tab in
                            let hidden = small && tab != leading
                            item(tab, small: small, width: width, height: height)
                                .animation(reveal(small)) { $0.opacity(hidden ? 0 : 1) }
                                .scaleEffect(hidden ? 0.76 : 1)
                                .allowsHitTesting(!hidden)
                                .accessibilityHidden(hidden)
                        }
                    }
                    .barGlass(tint)
                    Spacer(minLength: 0)
                    item(.search, small: small, width: width, height: height)
                        .padding(.leading, overlap)
                        .barGlass(tint)
                        .padding(.leading, -overlap)
                }
            }
            .frame(width: g.size.width, height: 60)
            .frosted(tint, in: BarFrost(tabs: small ? width : g.size.width, height: height))
            .overlay(alignment: .leading) {
                let half = slot / 2
                let middle = finger.map { min(max($0 - frame.minX, half), g.size.width - half) } ?? slot * (CGFloat(order.firstIndex(of: way.tab) ?? 0) + 0.5)
                lens(lifted: finger != nil, slot: slot)
                    .position(x: middle, y: 30)
                    .animation(reduce ? nil : .interactiveSpring(duration: finger == nil ? 0.42 : 0.18, extraBounce: finger == nil ? 0.12 : 0), value: middle)
                    .animation(reveal(small)) { $0.opacity(small ? 0 : 1) }
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .animation(reduce ? nil : .timingCurve(0.36, 0, 0.32, 1, duration: small ? 0.4 : 0.56), value: small)
            // A press stays the button's own; only a slide along the bar is taken from it.
            .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($finger) { v, x, _ in x = v.location.x }
                .onEnded { v in
                    let tab = order[Self.under(v.location.x - frame.minX, slot: slot, count: order.count)]
                    if tab != way.tab { way.press(tab, shrunk: false) }
                    BarDesk.shared.opens()
                }, including: small ? .subviews : .all)
            .sensoryFeedback(.selection, trigger: on) { old, new in old != nil && new != nil }
        }
        .frame(maxWidth: 440).frame(height: 60)
    }

    /// The mark on the tab that is open. Under a sliding finger it swells past the bar into clear glass that bends what is beneath it.
    private func lens(lifted: Bool, slot: CGFloat) -> some View {
        Capsule().fill(.white.opacity(lifted ? 0 : 0.14))
            .glassEffect(lifted ? .clear : .identity, in: .capsule)
            .frame(width: lifted ? slot + 12 : slot - 8, height: lifted ? 72 : 52)
            .animation(reduce ? nil : .bouncy(duration: 0.3), value: lifted)
    }

    // Give the glass room to open before the other icons and names appear.
    private func reveal(_ small: Bool) -> Animation? {
        guard !reduce else { return nil }
        return small ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.26).delay(0.16)
    }

    private func item(_ tab: PhoneTab, small: Bool, width: CGFloat, height: CGFloat) -> some View {
        let name = switch tab {
        case .home: tr("nav.home")
        case .discover: tr("nav.discover")
        case .library: tr("Library")
        case .search: tr("Search")
        }
        let icon = switch tab {
        case .home: TabMarks.home
        case .discover: TabMarks.discover
        case .library: TabMarks.library
        case .search: TabMarks.search
        }
        let selected = tab == way.tab
        return Button {
            if selected && !small && way.steps[tab]?.isEmpty == false {
                withAnimation { way.steps[tab] = [] }
            } else {
                way.press(tab, shrunk: small)
            }
            BarDesk.shared.opens()
        } label: {
            ZStack {
                icon.renderingMode(.template).offset(y: small ? 0 : -7)
                Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.72)
                    .padding(.horizontal, 4).offset(y: small ? 10 : 15)
                    .animation(reveal(small)) { $0.opacity(small ? 0 : 1) }
            }
            .foregroundStyle(.white)
            .frame(width: width, height: height)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
