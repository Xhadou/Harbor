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
    @State private var update: UpdateNotice?

    var body: some View {
        List {
            if query.isEmpty { groups } else { Found(query: query) }
        }
        .settingsList().navigationTitle(tr("nav.settings"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search settings"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { app.closeSettings() } } }
        .animation(Motion.quick, value: update?.newer)
        .task {
            guard update == nil else { return }
            let u = UpdateNotice(store: app.store, http: app.outside, version: AppModel.version)
            update = u
            // On its own: Settings closed again soon must not cost the day's answer.
            Task { await u.look() }
        }
    }

    @ViewBuilder private var groups: some View {
        if let p = app.active {
            Section {
                NavigationLink(value: Stop.profile(p.syncId)) {
                    HStack(spacing: 14) { Face(profile: p, size: 58); Line(p.name, app.username.map { "@" + $0.lowercased() }) }.padding(.vertical, 4)
                }
                Button { app.switchProfile() } label: { Label { Text(tr("Switch profile")) } icon: { NavigationMark("switchProfile", size: 22, fallback: "arrow.left.arrow.right") }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                page("profiles")
            }
        }
        if let v = update?.newer { Section { WebRow(title: tr("update.available"), text: tr("update.harborVersion", ["version": v]), page: UpdateNotice.page(v)) } }
        Section { page("harbor"); if app.seesStremio || app.active?.shareWith != nil { page("stremio") } }
        Section { page("addons"); page("sources"); page("metadata"); page("trackers") }
        Section { page("playback"); page("subtitles"); page("languages"); page("home"); page("titles") }
        if app.extras.usage.mayBeSeen { Section { page("storage"); page("usage") } }
        // A tablet has the system's own bar, which this doesn't reach.
        if UIDevice.current.userInterfaceIdiom == .phone { Section { BarGlassPicker() } header: { Text(tr("Bottom bar")) } footer: { Text(tr("Clear shows more of what is behind the bar. Tinted makes it easier to read.")) } }
        Section { page("advanced"); page("about") }
    }

    @ViewBuilder private func page(_ id: String) -> some View {
        if let p = SettingsCatalog.page(id) {
            NavigationLink(value: Stop.page(id)) { Label { Standing(tr(p.label), p.says?(app)) } icon: { p.navigationMark(size: 22) } }
        }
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
                Button { go(h) } label: { Line(tr(h.row.label), tr(h.page.label) == tr(h.row.label) ? nil : tr(h.page.label)) }
            }
        }
    }

    private func go(_ h: SettingsCatalog.Hit) {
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
