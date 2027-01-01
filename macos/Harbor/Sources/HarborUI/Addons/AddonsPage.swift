import HarborKit
import SwiftUI

/// Addons (addons.tsx): the community's directory to discover and browse, and the profile's own list.
struct AddonsPage: View {
    let model: AppModel
    @Bindable var desk: AddonDesk
    @State private var keys = SpotKeys()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool

    init(model: AppModel) { self.model = model; desk = model.extras.addons }

    private var active: Bool { model.pages.isEmpty && !searching && desk.sheet == nil && !desk.asksAge && !model.center.isOpen }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeading(title: Place.addons.title) { if model.seesStremio { tools } }
                    if model.seesStremio {
                        bar.padding(.horizontal, Theme.pageInset).padding(.top, 22)
                        if desk.tab == .browse, desk.filters { VStack(alignment: .leading, spacing: 10) { chips; modes }.padding(.horizontal, Theme.pageInset).padding(.top, 16).transition(.opacity.combined(with: .offset(y: -8))) }
                        ZStack(alignment: .topLeading) {
                            switch desk.tab {
                            case .discover: AddonDiscover(model: model, desk: desk).transition(swap)
                            case .browse: AddonBrowse(model: model, desk: desk).transition(swap)
                            case .installed: AddonsInstalled(model: model, desk: desk).transition(swap)
                            }
                        }
                        .padding(.top, 28)
                    } else {
                        Restricted(model: model, text: tr("Addons and their install links are restricted to the primary profile.")).settingsColumn().padding(.top, 28)
                    }
                }
                .padding(.bottom, 72)
                .background(alignment: .top) { PlaceTop() }
            }
            .topButton()
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background { if model.seesStremio, desk.tab == .discover { AddonGlow(desk: desk).transition(.opacity) } }
        .holdsKeys($focused, when: active && desk.sheet == nil && !desk.asksAge, model: model)
        .spotKeys(keys, start: "tab.0", back: model.back)
        .overlay { if desk.asksAge { AgeCheck(model: model, desk: desk).transition(.opacity) } }
        .animation(Motion.pick(Motion.open, reduce: model.reduceMotion), value: desk.asksAge)
        .task(id: model.active?.syncId) { if model.seesStremio { await desk.open() } }
        .onChange(of: desk.query) {
            if desk.query.isEmpty { if desk.tab == .browse { desk.restart() }; return }
            if desk.tab == .discover { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { desk.tab = .browse } }
            if desk.tab == .browse { desk.restart() }
        }
    }

    private var swap: AnyTransition { model.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)) }

    private var tools: some View {
        HStack(spacing: 14) {
            Button(action: askAdult) {
                HStack(spacing: 10) {
                    Text(tr("Adult")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    WhiteSwitch(on: desk.adult, flip: askAdult).scaleEffect(0.86)
                }
            }
            .buttonStyle(.plain).help(desk.adult ? tr("Hide adult addons") : tr("Show adult addons"))
            .spot("adult", radius: 18, press: askAdult)
            Button { desk.sheet = .install("") } label: { Label { Text(tr("Add from URL")) } icon: { NavigationMark("link", size: 16, fallback: "link") } }.buttonStyle(PillButton(large: true))
                .spot("add", radius: 22) { desk.sheet = .install("") }
        }
    }

    private func askAdult() {
        if desk.adult { model.change("showAdultAddons", false); adultChanged() } else { desk.asksAge = true }
    }

    private func adultChanged() {
        if !desk.adult, desk.category == "nsfw" { desk.category = nil }
        desk.restart()
    }

    private var bar: some View {
        HStack(spacing: 12) {
            SpotPills("tab", [(AddonDesk.Tab.discover, tr("Discover"), nil, tr("Popular community addons ranked by the public directory's stars. Install anything else by URL on the Browse tab.")),
                              (.browse, tr("Browse"), nil, nil), (.installed, tr("Installed"), desk.installed.count, nil)], picked: desk.tab) { desk.tab = $0 }
            if desk.tab == .browse {
                Button { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { desk.filters.toggle() } } label: {
                    HStack(spacing: 6) { NavigationMark(symbol: "chevron.forward", size: 16).rotationEffect(.degrees(desk.filters ? 90 : 0)).imageScale(.small); Text(desk.filters ? tr("Hide") : tr("Filters")) }
                }
                .buttonStyle(PillButton(large: true)).transition(.opacity)
                .spot("filters", radius: 22) { desk.filters.toggle() }
            }
            Spacer(minLength: 0)
            AddonField(prompt: tr("Search addons"), text: $desk.query, symbol: "magnifyingglass", focus: $searching).frame(minWidth: 130, maxWidth: 240)
                .onExitCommand { if desk.query.isEmpty { searching = false } else { desk.query = "" } }
                .spot("search", radius: 14) { searching = true }
        }
    }

    private var chips: some View {
        Flow(spacing: 8) {
            chip("all", tr("All"), on: desk.category == nil) { desk.category = nil }
            ForEach(desk.categories.filter { desk.adult || $0.slug != "nsfw" }, id: \.slug) { c in
                chip(c.slug, c.name.prefix(1).uppercased() + c.name.dropFirst(), on: desk.category == c.slug) { desk.category = c.slug }
            }
        }
    }

    private var modes: some View {
        Flow(spacing: 8) {
            ForEach([(AddonDesk.Mode.top, tr("Top rated"), tr("By community stars"), "star"), (.rising, tr("Top rising"), tr("Most starred in 24 hours"), "arrow.up.right"),
                     (.new, tr("Just added"), tr("Freshest on stremio-addons.net"), "sparkles")], id: \.0) { mode, label, help, symbol in
                chip(mode.rawValue, label, symbol: symbol, on: desk.mode == mode) { desk.mode = mode }.help(help)
            }
        }
    }

    private func chip(_ id: String, _ label: String, symbol: String? = nil, on: Bool, _ pick: @escaping () -> Void) -> some View {
        let go = { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { pick() }; desk.restart() }
        return Button(action: go) { if let symbol { Label(label, systemImage: symbol) } else { Text(label) } }
            .buttonStyle(PillButton(on: on)).accessibilityAddTraits(on ? .isSelected : [])
            .spot("chip.\(id)", radius: 19, press: go)
    }
}

// MARK: Discover

private struct AddonDiscover: View {
    let model: AppModel
    let desk: AddonDesk
    @State private var by = AddonDesk.Mode.rising

    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            if !desk.noSpotlight { AddonSpotlight(model: model, desk: desk).padding(.horizontal, Theme.pageInset).transition(.opacity) }
            VStack(alignment: .leading, spacing: 18) {
                AddonHeading(title: "\(tr("From")) stremio-addons.net", note: tr("Ranked by the {site} community from their public index.", ["site": "stremio-addons.net"])) {
                    HStack(spacing: 10) {
                        SpotPills("rail", [(AddonDesk.Mode.rising, tr("Trending"), nil, tr("Most starred in 24 hours")), (.top, tr("Top rated"), nil, tr("By community stars")),
                                           (.new, tr("Just added"), nil, tr("Freshest on stremio-addons.net"))], picked: by) { by = $0 }
                        Button(tr("Browse all")) { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { desk.category = nil; desk.tab = .browse } }
                            .buttonStyle(PillButton(large: true))
                            .spot("all", radius: 22) { desk.category = nil; desk.tab = .browse }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                if desk.unreached { Unreached(model: model) { await desk.fillRail(by) }.padding(.horizontal, Theme.pageInset).transition(.opacity) }
                ZStack(alignment: .topLeading) {
                    if let rail = desk.rail {
                        let new = rail.filter { desk.own($0.manifestId) == nil }
                        if new.isEmpty, desk.unreached { EmptyView() } else if new.isEmpty { Text(tr("No addons match these filters right now.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset) } else {
                            AddonCards(model: model, desk: desk, addons: new, place: "card").id(by).transition(.opacity)
                        }
                    } else {
                        HStack(spacing: 20) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.elevated.opacity(0.55)).frame(width: 280, height: 140) } }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Theme.pageInset).clipped().transition(.opacity)
                    }
                }
                .frame(minHeight: desk.unreached && desk.rail?.isEmpty == true ? 0 : 266, alignment: .topLeading)
            }
            categories.padding(.horizontal, Theme.pageInset)
        }
        .task(id: desk.adult) { await desk.pickSpotlight() }
        .task(id: "\(by) \(desk.adult)") { await desk.fillRail(by) }
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 18) {
            AddonHeading(title: tr("Browse by category"), note: tr("Six places to start. Tap one and we'll filter the catalog for you."))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                ForEach(CategoryTile.all, id: \.slug) { t in
                    CategoryButton(tile: t) {
                        withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { desk.category = t.slug; desk.tab = .browse }
                    }
                }
            }
        }
    }
}

/// The directory can't be reached: what is shown meanwhile is Stremio's own list.
private struct Unreached: View {
    let model: AppModel
    let again: () async -> Void
    @State private var busy = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "wifi.slash").foregroundStyle(Theme.inkMuted)
            Text(tr("Couldn't reach {site}", ["site": "stremio-addons.net"])).font(.system(size: 13.5)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            Button(busy ? tr("Checking") : tr("Try again"), action: go).buttonStyle(PillButton()).disabled(busy).spot("directory.again", on: !busy, radius: 19, press: go)
        }
        .padding(.horizontal, 18).padding(.vertical, 12).background(Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private func go() {
        busy = true
        Task { await again(); busy = false }
    }
}

private struct CategoryTile {
    let slug: String, title: String, blurb: String, symbol: String, from: UInt32, to: UInt32

    static let all = [
        CategoryTile(slug: "http+streams", title: trKey("Streaming"), blurb: trKey("Where your video comes from"), symbol: "play.rectangle", from: 0xF59E0B, to: 0xEA580C),
        CategoryTile(slug: "metadata", title: trKey("Catalogs"), blurb: trKey("Posters, ratings, lists"), symbol: "square.grid.2x2", from: 0x3B82F6, to: 0x4F46E5),
        CategoryTile(slug: "subtitles", title: trKey("Subtitles"), blurb: trKey("Captions in your language"), symbol: "captions.bubble", from: 0x8B5CF6, to: 0xC026D3),
        CategoryTile(slug: "anime", title: trKey("Anime"), blurb: trKey("Kitsu, MAL, season-aware"), symbol: "", from: 0xF43F5E, to: 0xDB2777),
        CategoryTile(slug: "torrents", title: trKey("Torrents"), blurb: trKey("P2P sources, debrid-ready"), symbol: "point.3.connected.trianglepath.dotted", from: 0x10B981, to: 0x0D9488),
        CategoryTile(slug: "live+tv", title: trKey("Live TV"), blurb: trKey("OTA channels + IPTV"), symbol: "antenna.radiowaves.left.and.right", from: 0x06B6D4, to: 0x0284C7),
    ]
}

private struct CategoryButton: View {
    let tile: CategoryTile
    let go: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Group { if tile.symbol.isEmpty { PlaceIcon(place: .anime, size: 24) } else { Image(systemName: tile.symbol) } }
                    .font(.system(size: 20)).foregroundStyle(Theme.ink).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr(tile.title)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr(tile.blurb)).font(Typeface.small).foregroundStyle(Theme.ink.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).frame(height: 84)
            .background(LinearGradient(colors: [Color(hex: tile.from, alpha: 0.32), Color(hex: tile.to, alpha: 0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .background(Theme.elevated)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .spot("tile.\(tile.slug)", press: go) { v, lit in v.lift(lit || over, width: 260) }
    }
}

/// The addon the directory talks about most, across the page.
private struct AddonSpotlight: View {
    let model: AppModel
    let desk: AddonDesk

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.elevated.opacity(desk.spotlight == nil ? 0.55 : 1)
            if let s = desk.spotlight { card(s.addon, rising: s.rising).transition(.opacity) }
        }
        .frame(height: max(290, CGFloat(320).fitted))
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
    }

    private func card(_ a: DirectoryAddon, rising: Bool) -> some View {
        ZStack(alignment: .bottomLeading) {
            AddonWash(addon: a.descriptor)
            if let b = a.background {
                Color.clear.overlay { RemoteImage(b, width: 1280, height: 720).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity) }.clipped().allowsHitTesting(false)
            }
            LinearGradient(colors: [Theme.canvas.opacity(0.9), Theme.canvas.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing).flipsForRightToLeftLayoutDirection(true)
            LinearGradient(colors: [.clear, Theme.canvas.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                Text(rising ? tr("Trending on {site}", ["site": "stremio-addons.net"]) : tr("Top rated on {site}", ["site": "stremio-addons.net"]))
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                HStack(spacing: 16) {
                    AddonMark(addon: a.descriptor, size: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(a.name).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                        HStack(spacing: 10) {
                            if a.stars > 0 { StarCount(stars: a.stars) }
                            if let up = desk.rise(a) { Text(up).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Theme.success) }
                        }
                    }
                }
                Text(a.description).font(Typeface.lead).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(3).lineSpacing(3).frame(maxWidth: 560, alignment: .leading)
                HStack(spacing: 10) {
                    AddonInstallButton(desk: desk, addon: a, large: true, place: "spotlight")
                    Button(tr("Details")) { model.open(.addon(a)) }.buttonStyle(PillButton(large: true)).spot("spotlight.more", radius: 22) { model.open(.addon(a)) }
                }
                .padding(.top, 2)
            }
            .padding(28)
        }
    }
}

// MARK: Browse

private struct AddonBrowse: View {
    let model: AppModel
    let desk: AddonDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if desk.unreached { Unreached(model: model) { desk.restart(); try? await Task.sleep(for: .seconds(1)) }.padding(.horizontal, Theme.pageInset).transition(.opacity) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 440), spacing: 12, alignment: .top)], spacing: 4) {
                ForEach(desk.rows) { a in
                    AddonRow(model: model, desk: desk, addon: a, place: "row.\(a.id)")
                        .onAppear { if a.id == desk.rows.last?.id { desk.more() } }
                }
                if desk.rows.isEmpty, !desk.ended {
                    ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 14).fill(Theme.elevated.opacity(0.45)).frame(height: 84).padding(.horizontal, 14) }
                }
            }
            .padding(.horizontal, Theme.pageInset - 14)
            if desk.ended {
                if !desk.rows.isEmpty {
                    if desk.mode != .rising {
                        Text(tr("You've reached the end · {n} addons", ["n": desk.rows.count])).font(Typeface.body).foregroundStyle(Theme.inkSubtle).frame(maxWidth: .infinity).padding(.top, 14)
                    }
                } else if desk.mode == .rising, desk.query.isEmpty, desk.category == nil {
                    PageNote(symbol: "chart.line.uptrend.xyaxis", title: tr("No velocity data yet"),
                             text: tr("Trending tracks star growth across your Loaf visits. Open the addons page again tomorrow and the top risers will appear here."))
                } else if !desk.unreached {
                    PageNote(symbol: "puzzlepiece.extension", title: tr("No addons match these filters right now."), text: "")
                }
            }
        }
        .onAppear { if desk.rows.isEmpty, !desk.ended { desk.more() } }
    }
}
