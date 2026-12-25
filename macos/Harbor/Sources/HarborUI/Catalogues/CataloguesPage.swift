import HarborKit
import SwiftUI

/// Catalogs (catalogs.tsx): everything the profile's addons offer, as rows of posters, and the list where
/// they are pinned, hidden and put on other pages.
struct CataloguesPage: View {
    let model: AppModel
    @Bindable var desk: CatalogueDesk
    @State private var nav = CardNav()
    @State private var keys = SpotKeys()
    /// The keys are among the rows; above them, among the controls.
    @State private var inRows = false
    @State private var viewport = CGSize.zero
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.windowWidth) private var windowWidth

    init(model: AppModel) { self.model = model; desk = model.extras.catalogues }

    private var active: Bool { model.pages.isEmpty && !searching && !model.center.isOpen }
    private var ready: Bool { model.browse != nil && !model.homeAwaited && !(model.homeLoading && model.browse?.descriptors.isEmpty != false) }

    var body: some View {
        let list = desk.list, loading = !ready
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeading(title: Place.catalogs.title, note: desk.arranging
                        ? tr("Choose what shows, what stays hidden, and what sits up top.")
                        : tr("Everything your addons offer, shown as posters. Scroll, search, or filter to what you want.")) {
                        if !list.all.isEmpty { customize }
                    }
                    if !list.all.isEmpty {
                        controls(list).padding(.horizontal, Theme.pageInset).padding(.top, 22)
                    }
                    if viewport.width > 0 {
                        ZStack(alignment: .topLeading) { content(list, loading, CardSizes(width: viewport.width, windowWidth: windowWidth)) }.padding(.top, 30)
                    }
                }
                .padding(.bottom, 72)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .holdsKeys($focused, when: active, model: model)
        .environment(\.spotKeys, keys)
        .onSideKeys { step in if inRows { nav.move(dx: step, dy: 0) }; return inRows ? .handled : .ignored }
        .onKeyPress(.leftArrow) { keys.move(dx: -1, dy: 0, start: "customize"); return .handled }
        .onKeyPress(.rightArrow) { keys.move(dx: 1, dy: 0, start: "customize"); return .handled }
        .onKeyPress(.upArrow) { up(); return .handled }
        .onKeyPress(.downArrow) { down(); return .handled }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in (inRows ? nav.press() : keys.press()) ? .handled : .ignored }
        .onKeyPress(.escape) {
            if desk.arranging { arrange() } else { model.back() }
            return .handled
        }
        .onAppear {
            nav.lines = { [desk] in Self.lines(desk) }
            nav.onDwell = { [desk, model] id in
                guard let c = desk.list.all.first(where: { $0.key == id.row }), let t = desk.grid(c)?.items.first(where: { $0.id == id.item }) else { return }
                model.browse?.rested(on: t)
            }
        }
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: desk.query)
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: desk.type)
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: desk.addon)
        .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: loading)
    }

    // MARK: Keys

    private static func lines(_ desk: CatalogueDesk) -> [CardNav.Line] {
        let l = desk.list
        return (l.pinned + l.shown.flatMap(\.catalogues)).map { .init(row: $0.key, items: desk.grid($0)?.items.map(\.id) ?? []) }
    }

    private func up() {
        if inRows {
            if nav.move(dx: 0, dy: -1) { return }
            inRows = false
            nav.set(nil)
        }
        keys.move(dx: 0, dy: -1, start: "customize")
    }

    private func down() {
        if inRows { nav.move(dx: 0, dy: 1); return }
        if keys.move(dx: 0, dy: 1, start: "customize") || desk.arranging { return }
        if nav.move(dx: 0, dy: 1) { inRows = true; keys.set(nil) }
    }

    // MARK: The top

    private var customize: some View {
        Button(action: arrange) { Label(desk.arranging ? tr("Done") : tr("Customize"), systemImage: desk.arranging ? "checkmark" : "pencil").contentTransition(.opacity) }
            .buttonStyle(PillButton(on: desk.arranging, large: true)).spot("customize", radius: 22, press: arrange)
    }

    private func arrange() {
        inRows = false
        nav.set(nil)
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { desk.arranging.toggle() }
    }

    private func controls(_ list: CatalogueList) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if !desk.arranging { CatalogueOpener(desk: desk, all: list.all, types: list.types).transition(.opacity.combined(with: .offset(y: -8))) }
            Flow(spacing: 10) {
                AddonField(prompt: tr("Search catalogs"), text: $desk.query, symbol: "magnifyingglass", focus: $searching).frame(width: 280)
                    .onExitCommand { if desk.query.isEmpty { searching = false } else { desk.query = "" } }
                    .spot("search", radius: 14) { searching = true }
                if list.types.count > 1 {
                    SpotPills("type", [(value: String?.none, label: tr("All"), count: nil, help: nil)] + list.types.map { (value: Optional($0), label: CatalogueDesk.label($0), count: nil, help: nil) }, picked: desk.type) { desk.type = $0 }
                }
                if list.addons.count > 1 {
                    PickPill(options: [.init(value: nil, label: tr("All addons"))] + list.addons.map { .init(value: Optional($0.name), label: $0.name, logo: $0.logo, count: $0.catalogues.count) },
                             picked: desk.addon, logos: true, id: "addon") { desk.addon = $0 }
                }
            }
        }
    }

    // MARK: Below it

    @ViewBuilder private func content(_ list: CatalogueList, _ loading: Bool, _ sizes: CardSizes) -> some View {
        if loading {
            VStack(alignment: .leading, spacing: 44) { ForEach(0..<3, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) } }.transition(.opacity)
        } else if list.all.isEmpty {
            PageNote(symbol: "puzzlepiece.extension", title: tr("No catalogs yet"), text: tr("Install a Stremio addon and its catalogs show up here as poster rails, ready to browse."),
                     action: (tr("Browse addons"), { model.backToPlace(.addons) }))
        } else if list.filtered.isEmpty {
            PageNote(symbol: "magnifyingglass", title: tr("No catalogs match your search."), text: "")
        } else if desk.arranging {
            CatalogueArranger(model: model, desk: desk, list: list).transition(.opacity)
        } else if list.pinned.isEmpty, list.shown.isEmpty {
            PageNote(symbol: "eye.slash", title: list.filtered.count == 1 ? tr("You've hidden the one catalog that matched.") : tr("You've hidden every catalog that matched."), text: "",
                     action: (tr("Customize"), arrange))
        } else {
            rows(list, sizes).transition(.opacity)
        }
    }

    private func rows(_ list: CatalogueList, _ sizes: CardSizes) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if !list.pinned.isEmpty { section(tr("Pinned"), count: list.pinned.count) { Image(systemName: "pin").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.inkMuted) } }
            ForEach(list.pinned) { CatalogueRow(model: model, desk: desk, nav: nav, catalogue: $0, sizes: sizes) }
            ForEach(list.shown) { s in
                section(s.name, count: s.catalogues.count) { SourceLogo(logo: s.logo, name: s.name, size: 26) }
                ForEach(s.catalogues) { CatalogueRow(model: model, desk: desk, nav: nav, catalogue: $0, sizes: sizes) }
            }
        }
    }

    private func section<Mark: View>(_ name: String, count: Int, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 10) {
            mark()
            Text(name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(verbatim: "\(count)").font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkSubtle)
        }
        .padding(.horizontal, Theme.pageInset).padding(.top, 10).padding(.bottom, 24)
    }
}

/// One catalogue's posters, asked for as it comes near; gone when there is nothing in it.
private struct CatalogueRow: View {
    let model: AppModel
    let desk: CatalogueDesk
    let nav: CardNav
    let catalogue: AddonCatalogue
    let sizes: CardSizes

    var body: some View {
        if let grid = desk.grid(catalogue) {
            let empty = grid.items.isEmpty && (grid.done || grid.failure != nil)
            ZStack(alignment: .topLeading) {
                if grid.items.isEmpty, !empty {
                    RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5).transition(.opacity)
                } else if !empty {
                    TitleRow(model: model, session: model.browse, nav: nav, row: catalogue.key, title: catalogue.name, kicker: CatalogueDesk.label(catalogue.type), items: grid.items, sizes: sizes, first: true,
                             all: { desk.open(catalogue) }, more: grid.more).equatable().transition(.opacity)
                }
            }
            .padding(.bottom, empty ? 0 : 44)
            .animation(Motion.quick, value: grid.items.isEmpty)
            .animation(Motion.quick, value: empty)
            .onAppear { if grid.items.isEmpty { grid.more() } }
        }
    }
}

/// Picks one catalogue to open in full (catalog-browser.tsx).
private struct CatalogueOpener: View {
    let desk: CatalogueDesk
    let all: [AddonCatalogue]
    let types: [String]

    var body: some View {
        let type = desk.browseType.flatMap { types.contains($0) ? $0 : nil } ?? types.first ?? ""
        let of = all.filter { $0.type == type }
        let now = of.first { $0.key == desk.browseKey } ?? of.first
        let genre = desk.genre.flatMap { g in now?.genres.contains(g) == true ? g : nil }
        let go = { if let now { desk.open(now, genre: genre) } }
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Browse your catalogs")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Flow(spacing: 10) {
                PickPill(label: tr("Type"), options: types.map { .init(value: $0, label: CatalogueDesk.label($0)) }, picked: type, id: "open.type") { desk.browseType = $0; desk.browseKey = nil; desk.genre = nil }
                PickPill(label: tr("Catalog"), options: of.map { .init(value: $0.key, label: $0.name, note: $0.addon, logo: $0.logo) }, picked: now?.key ?? "", logos: true, id: "open.one") { desk.browseKey = $0; desk.genre = nil }
                if let g = now?.genres, !g.isEmpty {
                    PickPill(label: tr("Genre"), options: [.init(value: nil, label: tr("All genres"))] + g.map { .init(value: Optional($0), label: $0) }, picked: genre, id: "open.genre") { desk.genre = $0 }
                        .transition(.opacity)
                }
                Button(tr("Browse"), action: go).buttonStyle(PillButton(on: true, large: true)).disabled(now == nil).spot("open.go", radius: 22, press: go)
            }
            .animation(Motion.quick, value: now?.genres.isEmpty)
        }
    }
}

/// A row that moves up among the pinned ones is another row: with one id a lazy list keeps the old one.
private extension AddonCatalogue { var pinId: String { "pin.\(key)" } }

/// The list the catalogues are arranged in (catalog-manage-list.tsx).
private struct CatalogueArranger: View {
    let model: AppModel
    let desk: CatalogueDesk
    let list: CatalogueList

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text(tr("Pin the catalogs you want up top, hide the ones you never open, and reorder your pinned rails. Your browse view updates instantly."))
                .font(Typeface.lead).foregroundStyle(Theme.inkMuted).lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 720, alignment: .leading).padding(.bottom, 26)
            if !list.pinned.isEmpty {
                heading(tr("Pinned to top")) { Image(systemName: "pin").foregroundStyle(Theme.inkMuted) }
                ForEach(Array(list.pinned.enumerated()), id: \.element.pinId) { i, c in row(c, at: i) }
                Color.clear.frame(height: 26)
            }
            ForEach(list.rest) { s in
                heading(s.name) { SourceLogo(logo: s.logo, name: s.name, size: 20) }
                ForEach(s.catalogues, id: \.key) { c in row(c, at: nil) }
                Color.clear.frame(height: 26)
            }
        }
        .frame(maxWidth: 1000, alignment: .leading).padding(.horizontal, Theme.pageInset)
    }

    private func heading<Mark: View>(_ name: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 9) { mark(); Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink) }.padding(.bottom, 8)
    }

    private func row(_ c: AddonCatalogue, at: Int?) -> some View {
        let hidden = desk.isHidden(c)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                SourceLogo(logo: c.logo, name: c.addon, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                    Text("\(c.addon) · \(CatalogueDesk.label(c.type))").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
                .lineLimit(1).opacity(hidden ? 0.45 : 1)
                Spacer(minLength: 10)
                if let at {
                    icon("chevron.up", tr("Move up"), "up", c, on: at > 0) { desk.move(c, by: -1, among: list.pinned) }
                    icon("chevron.down", tr("Move down"), "down", c, on: at < list.pinned.count - 1) { desk.move(c, by: 1, among: list.pinned) }
                }
                SectionsPill(desk: desk, catalogue: c)
                icon(hidden ? "eye.slash" : "eye", hidden ? tr("Show this catalog") : tr("Hide this catalog"), "hide", c) { desk.hide(c) }
                icon(at == nil ? "pin" : "pin.slash", at == nil ? tr("Pin to top") : tr("Unpin"), "pin", c) { desk.pin(c) }
            }
            .frame(height: 58)
            if desk.full == c.key {
                Text(tr("You can add up to {count} catalogs. Remove one first.", ["count": PinnedCatalogues.most])).font(Typeface.small).foregroundStyle(Theme.danger).padding(.bottom, 10).transition(.opacity)
            }
        }
    }

    private func icon(_ symbol: String, _ label: String, _ id: String, _ c: AddonCatalogue, on: Bool = true, _ act: @escaping () -> Void) -> some View {
        SettingIcon(symbol: symbol, label: label, action: act).disabled(!on).contentTransition(.symbolEffect(.replace)).spot("\(id).\(c.key)", on: on, radius: 19, press: act)
    }
}

/// Which pages show it as a row (catalog-section-picker.tsx).
private struct SectionsPill: View {
    let desk: CatalogueDesk
    let catalogue: AddonCatalogue
    @State private var open = false

    private static func name(_ s: PinnedCatalogues.Section) -> String {
        switch s {
        case .home: tr("Home")
        case .movies: tr("Movies")
        case .shows: tr("Shows")
        case .anime: tr("Anime")
        }
    }

    var body: some View {
        let on = desk.pins.sections(catalogue.key)
        Button { open = true } label: {
            HStack(spacing: 6) {
                Text(on.isEmpty ? tr("Catalogs only") : PinnedCatalogues.Section.allCases.filter(on.contains).map(Self.name).joined(separator: ", ")).contentTransition(.opacity).frame(maxWidth: .infinity)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            }
            // One width: the list of pages stays put while they are switched.
            .foregroundStyle(on.isEmpty ? Theme.inkMuted : Theme.ink).frame(width: 150)
        }
        .buttonStyle(PillButton())
        .panelPopover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Show in")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                ForEach(PinnedCatalogues.Section.allCases, id: \.self) { s in
                    HStack { Text(Self.name(s)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink); Spacer(minLength: 40); WhiteSwitch(on: on.contains(s), flip: { desk.toggle(catalogue, s) }).scaleEffect(0.86) }
                }
                if desk.full == catalogue.key {
                    Text(tr("You can add up to {count} catalogs. Remove one first.", ["count": PinnedCatalogues.most])).font(Typeface.small).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18).frame(width: 230)
        }
        .spot("show.\(catalogue.key)", radius: 19) { open = true }
        .accessibilityLabel("\(tr("Show in")): \(catalogue.name)")
    }
}

/// One catalogue in full, or a genre of it.
struct CatalogueScreen: View {
    let model: AppModel
    let session: BrowseSession
    let catalogue: AddonCatalogue
    let genre: String?
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    var body: some View {
        let grid = model.extras.catalogues.grid(catalogue, genre: genre)
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "grid", items: grid?.items.map(\.id) ?? [], columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            PageHeading(title: genre.map { "\(catalogue.name) · \($0)" } ?? catalogue.name, note: "\(catalogue.addon) · \(CatalogueDesk.label(catalogue.type))", under: true).padding(.bottom, 28)
            if let grid {
                if let why = grid.failure, grid.items.isEmpty { FailureNote(why: why, model: model, retry: grid.more) } else if grid.done, grid.items.isEmpty {
                    PageNote(symbol: "film.stack", title: tr("Nothing here yet."), text: tr("Nothing matches. Try something else."))
                } else {
                    TitleGridView(model: model, session: session, nav: nav, row: "grid", items: grid.items, sizes: sizes, loading: !grid.done, more: grid.more)
                }
            }
        }
        .onAppear {
            if grid?.items.isEmpty == true { grid?.more() }
            nav.onDwell = { id in if let t = grid?.items.first(where: { $0.id == id.item }) { session.rested(on: t) } }
        }
    }
}
