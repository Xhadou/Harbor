import HarborKit
import SwiftUI

/// The pages of Settings, one inside another.
struct SettingsPages: View {
    @Environment(AppModel.self) private var app
    @State private var way = SettingsWay.shared

    var body: some View {
        NavigationStack(path: $way.path) {
            RootPage().navigationDestination(for: Stop.self) { StopPage(stop: $0) }
        }
        .asks(Binding { app.center.dialog?.question } set: { if $0 == nil { app.center.closeDialog() } })
        .sheet(isPresented: Binding { way.connects != nil } set: { if !$0 { way.connects = nil } }) { if let t = way.connects { ConnectTracker(tracker: t).environment(app) } }
        .tells(app)
        .task(id: app.active?.syncId) { await app.readConnections() }
    }
}

private struct RootPage: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var door = SettingsWay.shared
    @FocusState private var typing: Bool
    @State private var update: UpdateNotice?

    var body: some View {
        ZStack {
            if door.searching {
                List {
                    if query.isEmpty { SettingsBeforeSearch(pick: { query = $0 }, go: Found.go) }
                    else { Found(query: query) }
                }
                    .settingsList().scrollDismissesKeyboard(.immediately)
                    // Asked for by the button, so the keyboard comes with the field.
                    .onAppear { typing = true }
                    .transition(.opacity)
            } else { HubPage(update: update).transition(.opacity) }
        }
        .navigationTitle(tr("nav.settings")).navigationBarTitleDisplayMode(.inline)
        // The row at the top is the page's own: the system's bar and field come and go on their own time.
        .toolbarVisibility(.hidden, for: .navigationBar)
        .safeAreaBar(edge: .top, spacing: 0) {
            ZStack {
                if door.searching {
                    SearchField(text: $query, writes: $typing, prompt: tr("Search settings"), done: {}, open: true) { search(false) }
                        // Out of the button that asked for it.
                        .transition(.scale(scale: 0.12, anchor: .trailing).combined(with: .opacity))
                } else {
                    HStack {
                        circle("chevron.backward", tr("Back")) { app.closeSettings() }
                        Spacer(minLength: 0)
                        circle("magnifyingglass", tr("Search settings")) { search(true) }
                    }
                    .overlay { Text(tr("nav.settings")).font(.headline).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
                    .padding(.horizontal, 16).transition(.opacity)
                }
            }
            .frame(minHeight: 48).padding(.bottom, 8)
        }
        .onChange(of: door.searching) { _, on in if !on { query = "" } }
        .animation(Motion.quick, value: update?.newer)
        .task {
            guard update == nil else { return }
            let u = UpdateNotice(store: app.store, http: app.outside, version: AppModel.version)
            update = u
            // On its own: Settings closed again soon must not cost the day's answer.
            Task { await u.look() }
        }
    }

    private func circle(_ symbol: String, _ label: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) { Image(systemName: symbol).font(.headline).foregroundStyle(Theme.ink).frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: .circle).contentShape(.circle) }
            .accessibilityLabel(label)
    }

    private func search(_ on: Bool) {
        if !on { typing = false }
        withAnimation(Motion.open) { door.searching = on }
    }
}

/// What a search finds, under the page it is on.
private struct Found: View {
    let query: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let all = SettingsCatalog.hits(app), hits = SettingsCatalog.search(all).matches(query).prefix(40).map { all[$0] }
        if hits.isEmpty { Unfound(query: query).listRowBackground(Color.clear) } else {
            ForEach(hits) { h in
                Button { Self.go(h) } label: { Line(tr(h.row.label), tr(h.page.label) == tr(h.row.label) ? nil : tr(h.page.label)) }
            }
        }
    }

    static func go(_ h: SettingsCatalog.Hit) {
        System.endTyping()
        let way = SettingsWay.shared
        way.path = SettingsCatalog.way(to: h.page.id)
        // Lit once the page is there, and not for good.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            way.found = h.row.id
            try? await Task.sleep(for: .seconds(1.6))
            if way.found == h.row.id { way.found = nil }
        }
    }
}

/// The page a stop stands for.
struct StopPage: View {
    let stop: Stop
    @Environment(AppModel.self) private var app

    var body: some View { if let why = stop.refused(app) { RestrictedPage(title: tr("Addons"), text: why) } else if !stop.hidden(app) { page } }

    @ViewBuilder private var page: some View {
        switch stop {
        case .page("profiles"): ProfilesPage()
        case .page("harbor"): HarborPage()
        case .page("stremio"): StremioPage()
        case .page("addons"): AddonsPage()
        case .page("trackers"): TrackersPage()
        case .page("storage"): StoragePage()
        case .page("usage"): UsagePage()
        case .savedAll: SavedPage()
        case .saved(let id): SavedTitlePage(id: id)
        case .usedMost(let period): UsedMostPage(period: period)
        case .page("about"): AboutHarbor()
        case .page("home.rows"): HomeRowsPage()
        case .page(let id): if let p = SettingsCatalog.page(id) { CatalogPage(page: p) }
        case .profile(let id): ProfilePage(id: id)
        case .picture(let id): if let p = app.profiles.first(where: { $0.syncId == id }) {
            let own = OwnPictures.shared.image(id) != nil
            PicturePage(kid: p.kid, colour: p.color, worn: p.avatar, taken: own) { app.wear($0, p) }
        }
        case .bring(let id): if let p = app.profiles.first(where: { $0.syncId == id }), let main = app.primary { BringPage(from: main, to: p) }
        case .heir: HeirPage()
        case .pick(let id): if let r = SettingsCatalog.row(id) { PickPage(row: r) }
        case .order(let id): if let r = SettingsCatalog.row(id) { OrderPage(row: r) }
        case .homeLanguages: HomeLanguagesPage()
        case .adult: AdultPage()
        case .key(let f): if let r = SettingsCatalog.keyRow(f) { KeyPage(row: r) }
        case .guide(let f): if let g = KeyHelp.of(f)?.guide { GuidePage(guide: g) }
        case .addon(let a): AddonPage(addon: DirectoryAddon(descriptor: a))
        case .listed(let a): AddonPage(addon: a)
        case .addonOrder: AddonOrderPage()
        case .directory: DirectoryPage()
        case .credits: CreditsPage()
        case .licence(let name): LicencePage(name: name)
        }
    }
}

/// A page of the catalogue, its sections one under another.
struct CatalogPage: View {
    let page: SettingsPage
    @State private var way = SettingsWay.shared

    var body: some View {
        ScrollViewReader { proxy in
            List { ForEach(Array(page.tabs.flatMap(\.sections).enumerated()), id: \.offset) { SectionView(section: $1) }; if page.id == "playback" { TrailerSettings() } }
                .onChange(of: way.found, initial: true) { _, id in if let id { withAnimation(Motion.open) { proxy.scrollTo(id, anchor: .center) } } }
        }
        .settingsList().navigationTitle(tr(page.label))
    }
}
