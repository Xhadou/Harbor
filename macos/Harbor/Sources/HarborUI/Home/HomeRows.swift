import HarborKit
import SwiftUI

// Home's own rows, the ones Settings add to it, and arranging them where they stand
// (views/home/row-controls.tsx, customize-bar.tsx, new-episodes-section.tsx).

extension AppModel {
    var curatesHome: Bool { setting("homeMode")?.string != "classic" }

    func curatedRows() async -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return [] }
        let specs = b.browsing.homeRows(), hidden = homeArrangement.hidden
        let lists = await b.browsing.firstTitles(specs)
        return zip(specs, lists).compactMap { s, list in
            var seen = Set<String>()
            let items = list.filter { seen.insert($0.id).inserted }.prefix(30).map(TitleRef.init)
            guard !items.isEmpty || hidden.contains(s.key) else { return nil }
            return ShelfRow(id: s.key, title: tr(s.title), addon: nil, type: items.first?.type ?? "movie", items: Array(items), key: s.key,
                            whole: CuratedHome.repeating.contains(s.key) ? true : nil)
        }
    }

    /// The curated Home: the first row leads as its Top 10, and no title stands in two rows.
    func curatedRowsFinished(_ rows: [ShelfRow], _ look: HomeArrangement) -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return rows }
        var rows = rows
        func own(_ r: ShelfRow) -> Bool { !r.isTitles || r.isOwnList || r.addon == tr("Pinned") || LaterHome.isLater(r.id) }
        if !look.hidden.contains("top10"), let i = rows.firstIndex(where: { !own($0) }), rows[i].items.count >= 10, rows[i].ranked != true {
            let r = rows[i]
            let name = r.title.localizedCaseInsensitiveContains("top") ? r.title : tr("Top 10 {name}", ["name": r.title])
            rows[i] = ShelfRow(id: r.id, title: name, addon: r.addon, type: r.type, items: Array(r.items.prefix(10)), key: r.key, ranked: true, whole: true)
        }
        let all = flag("homeShowAllAddonRows")
        return CuratedHome.apart(rows, id: { $0.items.map(\.id) }, whole: { own($0) || $0.whole == true || $0.ranked == true || all && !$0.id.hasPrefix("tmdb-") && !$0.id.hasPrefix("cinemeta-") }) { r, seen in
            var r = r
            r.items.removeAll { seen.contains($0.id) }
            return r
        }
    }

    /// Home's parts that a setting changes without loading it anew.
    func homeFollows(_ keys: Set<String>) {
        if !keys.isDisjoint(with: ["cwAdvanceNext", "cwHideCaughtUp", "animeCwEnd", "cwSources"]) { refreshContinue() }
        if keys.contains("cwSnapshotRetentionDays") { frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs()); framesChanged() }
        if keys.contains("homeNewEpisodes"), let p = active { Task { await findNewEpisodes(p) } }
    }

    /// The cards ask for their pictures again.
    func framesChanged() { withAnimation(Motion.quick) { framesTurn += 1 } }

    // MARK: New episodes

    func findNewEpisodes(_ p: Profile) async {
        frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs())
        guard flag("homeNewEpisodes"), !p.kid, !homeArrangement.hidden.contains("new-episodes") else {
            if !newEpisodes.isEmpty { withAnimation(Motion.quick) { newEpisodes = [] } }
            return
        }
        let places = privateWatching ? await vault.privatePlaces(p.syncId) : library.filter { !$0.removed || $0.temp }
        let shows = Array(places.filter { $0.type == "series" && $0.id.hasPrefix("tt") && $0.state?.lastWatched ?? $0.mtime != "" }.prefix(NewEpisodes.maxSeries))
        let pages = await showPages(shows)
        var seen: [String: Set<String>] = [:]
        for s in shows { if let m = pages[s.id] { seen[s.id] = await watched(m, place: s).episodes } }
        let gone = NewEpisodes.dismissed(store, owner: p.syncId)
        let watched = seen
        let found = await NewEpisodes.find(shows, now: nowMs(), episodesOf: { i in pages[i.id].map { ShowEpisodes(videos: $0.videos, poster: $0.poster) } }) { @Sendable i, _ in watched[i.id] ?? [] }
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes = found.filter { !gone.contains($0.key) } }
    }

    func dismissEpisodes(_ keys: [String]) {
        guard let p = active else { return }
        NewEpisodes.dismiss(store, owner: p.syncId, keys: keys)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes.removeAll { keys.contains($0.key) } }
    }

    fileprivate func play(_ e: NewEpisode) { launch(SourcesRequest(title: e.show, videoId: e.videoId, startMs: nil)) }

    fileprivate func openEpisode(_ e: NewEpisode, from rect: CGRect?) {
        asked = (e.seriesId, e.videoId)
        open(e.show, from: rect.map { PageOrigin(rect: $0, art: e.still ?? e.poster, aspect: 9 / 16) })
    }
}

extension NewEpisode: Identifiable {
    public var id: String { key }
    fileprivate var show: TitleRef { TitleRef(id: seriesId, type: "series", name: seriesName, poster: poster) }
}

struct NewEpisodesRow: View {
    let model: AppModel
    let nav: CardNav
    let sizes: CardSizes
    static let row = "new-episodes"
    @Environment(\.cardLook) private var look

    @MainActor static func line(_ model: AppModel) -> CardNav.Line { .init(row: row, items: model.newEpisodes.map(\.key)) }

    var body: some View {
        let items = model.newEpisodes, picture = sizes.wide * 9 / 16, opens = look.previews ? sizes.wide : nil, clear = { model.dismissEpisodes(items.map(\.key)) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("New Episodes"), kicker: "\(items.count)")
                    .environment(\.rowTools, AnyView(QuietButton(title: tr("Dismiss all"), action: clear).ends(Self.row, nav, clear)))
                Strip(row: Self.row, items: items, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words, opens: opens) { e, rect in nav.previews.stop(); model.openEpisode(e, from: rect) } card: { e, _, lit in
                    let _ = nav.clearing(CardID(row: Self.row, item: e.key)) { model.dismissEpisodes([e.key]) }
                    NewEpisodeCard(episode: e, width: sizes.wide, lit: lit, previews: opens != nil && nav.previews.open == CardID(row: Self.row, item: e.key) ? nav.previews : nil,
                                   play: { model.play(e) }, more: { model.openEpisode(e, from: nil) }) { model.dismissEpisodes([e.key]) }
                        .panelMenu {
                            Button(tr("Play"), systemImage: "play") { model.play(e) }
                            Button(tr("More info"), systemImage: "info.circle") { model.openEpisode(e, from: nil) }
                            PanelRule()
                            Button(tr("Dismiss"), systemImage: "xmark") { model.dismissEpisodes([e.key]) }
                        }
                }
                .onChange(of: opens == nil ? [] : items, initial: true) { _, list in
                    nav.previews.model = model
                    nav.previews.kinds[Self.row] = .init(title: { id in list.first { $0.key == id }?.show })
                }
                .onDisappear { if nav.previews.open?.row == Self.row { nav.previews.stop() } }
            }
            .id(Self.row)
            .transition(.opacity)
        }
    }
}

private struct NewEpisodeCard: View {
    let episode: NewEpisode
    let width: CGFloat
    let lit: Bool
    /// The show's trailer plays where the picture is.
    var previews: CardPreviews?
    let play: () -> Void
    let more: () -> Void
    let dismiss: () -> Void
    @Environment(\.cardLook) private var look

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(episodeStill(episode.still, sharp: true) ?? episode.poster, width: width, height: height)
                .frame(width: width, height: height).background(Theme.elevated)
                .overlay { if let previews { PreviewPicture(art: nil, previews: previews, width: width, height: height).transition(.opacity) } }
                // Clear of the trailer's own sign, which stands at the end.
                .overlay(alignment: previews == nil ? .topTrailing : .topLeading) { if lit { CardCross(label: tr("Dismiss"), action: dismiss).padding(8).transition(.opacity) } }
                .animation(Motion.quick, value: lit)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.seriesName).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(tr("S{s} E{e}", ["s": episode.season, "e": episode.episode]) + (episode.title.isEmpty ? "" : " · \(episode.title)"))
                    .font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
            .overlay(alignment: .trailing) {
                if let previews { UnderButtons(play: (tr("Play"), { previews.stop(); play() }), more: (tr("More info"), { previews.stop(); more() })) }
            }
            .belowLift(lit, width: width, height: height)
        }
    }
}

/// The cross that takes a card off its row.
struct CardCross: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.6), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// Words that press, beside a row's name.
struct QuietButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void
    @State private var over = false
    @Environment(\.keyLit) private var keyed

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(over || keyed ? Theme.ink : Theme.inkMuted)
            // What the keys stand on is seen from across the row.
            .background { Capsule().fill(Theme.ink.opacity(keyed ? 0.12 : 0)).padding(.horizontal, -10).padding(.vertical, -5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over).animation(Motion.quick, value: keyed)
    }

    /// Reached with the arrow keys after the last card of `row`.
    func ends(_ row: String, _ nav: CardNav, _ action: @escaping () -> Void) -> some View { reached(nav, CardID(row: row, item: CardNav.end), action) }
}

// MARK: Arranging

extension EnvironmentValues {
    /// What stands at the end of a row's heading.
    @Entry var rowTools: AnyView?
    /// The name the profile gave the row.
    @Entry var rowName: String?
}

/// A row of Home, with its buttons beside its name while Home is arranged.
struct ArrangedRow: ViewModifier {
    let model: AppModel
    let nav: CardNav
    let row: ShelfRow

    func body(content: Content) -> some View {
        content.environment(\.rowTools, model.arranging ? AnyView(RowTools(model: model, nav: nav, row: row)) : nil)
    }
}

private struct RowTools: View {
    let model: AppModel
    let nav: CardNav
    let row: ShelfRow

    var body: some View {
        let key = row.key ?? row.id, look = model.homeArrangement
        let keys = look.ordered(model.center.homeChoices.map(\.key)), shown = model.home.rows.map { $0.key ?? $0.id }
        // The first row is a Top 10 without having been made one.
        let top = row.ranked == true && !look.numerals.contains(key)
        let at = shown.firstIndex(of: key) ?? 0, numbered = top || look.numerals.contains(key), leads = look.heroSource == key
        ArrangeTools(nav: nav, row: row.id, items: [
            .init(tool: .up, symbol: "chevron.up", label: tr("Move up"), off: at == 0) { place(key, at: shown[at - 1], keys) },
            .init(tool: .down, symbol: "chevron.down", label: tr("Move down"), off: at >= shown.count - 1) { place(key, at: shown[at + 1], keys) },
            .init(tool: .numbers, symbol: numbered ? "list.number" : "textformat.123",
                  label: numbered ? tr("Show as a normal row") : row.items.count >= 10 ? tr("Show as a Top 10 with big numerals") : tr("Needs at least 10 titles for the Top 10 look"),
                  off: !numbered && (row.items.count < 10 || !row.isTitles)) { model.arrangeHome { $0 = top ? HomeArrangement.hide($0, HomeArrangement.Part.topTen.rawValue, true) : HomeArrangement.number($0, key, !numbered) } },
            .init(tool: .lead, symbol: leads ? "star.fill" : "star", label: leads ? tr("Stop feeding the hero carousel (back to automatic)") : tr("Feature this catalog in the hero carousel"),
                  off: !leads && !row.items.contains { $0.backdrop != nil }) { model.arrangeHome { $0 = HomeArrangement.feature($0, leads ? nil : key) } },
            .init(tool: .rename, symbol: "pencil", label: tr("Rename row")) { rename(key) },
            .init(tool: .hide, symbol: "eye.slash", label: tr("Hide row")) { model.arrangeHome { $0 = HomeArrangement.hide($0, key, true) } },
        ] + (row.isFolders ? [.init(tool: .delete, symbol: "trash", label: tr("Delete custom source")) { model.arrangeHome { $0 = HomeArrangement.remove($0, source: String(key.dropFirst("source-".count))) } }] : []))
    }

    private func place(_ key: String, at other: String, _ keys: [String]) { model.arrangeHome { $0 = HomeArrangement.place($0, key, at: other, among: keys) } }

    private func rename(_ key: String) {
        let own = model.center.homeChoices.first { $0.key == key }?.name ?? row.title, now = model.homeArrangement.renamed[key] ?? own, model = model
        model.desk.ask { close in
            NameDialog(title: tr("Rename row"), placeholder: own, text: now, action: tr("common.save"), go: { typed in
                let name = typed.trimmingCharacters(in: .whitespaces) == own ? "" : typed
                model.arrangeHome { $0 = HomeArrangement.rename($0, key, name) }
            }, close: close, blankAllowed: true)
        }
    }
}

extension RowTools {
    static func all(_ row: ShelfRow) -> [ArrangeTools.Tool] { [.up, .down, .numbers, .lead, .rename, .hide] + (row.isFolders ? [.delete] : []) }
}

/// What of Home isn't one of its rows can only be hidden.
struct ArrangedPart: ViewModifier {
    let model: AppModel
    let nav: CardNav
    let part: HomeArrangement.Part

    func body(content: Content) -> some View {
        content.environment(\.rowTools, model.arranging ? AnyView(ArrangeTools(nav: nav, row: part.rawValue, items: [
            .init(tool: .hide, symbol: "eye.slash", label: tr("Hide row")) { model.arrangeHome { [part] in $0 = HomeArrangement.hide($0, part.rawValue, true) } },
        ])) : nil)
    }
}

extension HomeArrangement.Part {
    @MainActor var name: String {
        switch self {
        case .hero: tr("Featured hero")
        case .again: tr("Continue Watching")
        case .newEpisodes: tr("New Episodes")
        case .topTen: tr("Top 10 Trending This Week")
        case .collections: tr("Collections")
        }
    }
}

/// The film series on Home, as on Discover.
struct SeriesRow: View {
    let model: AppModel
    let nav: CardNav
    let sizes: CardSizes
    static let row = "film-series"

    @MainActor static func session(_ model: AppModel) -> BrowseSession? {
        guard model.curatesHome, model.homeArrangement.shows(.collections), let b = model.browse, !b.isKid, b.hasKey else { return nil }
        return b
    }

    var body: some View {
        if let b = Self.session(model) {
            SagaRow(model: model, session: b, nav: nav, row: Self.row, sizes: sizes)
            .modifier(ArrangedPart(model: model, nav: nav, part: .collections))
            .transition(.opacity)
        }
    }
}

/// The end of Home, where arranging it begins.
struct ArrangeHome: View {
    let model: AppModel
    let nav: CardNav

    @State private var opener = MenuOpener()

    /// Everything hidden, with the names it goes by.
    @MainActor private static func hidden(_ model: AppModel) -> [(key: String, name: String)] {
        let look = model.homeArrangement
        return HomeArrangement.Part.allCases.filter { !look.shows($0) }.map { ($0.rawValue, $0.name) }
            + model.center.homeChoices.filter { look.hidden.contains($0.key) }.map { ($0.key, look.renamed[$0.key] ?? $0.name) }
    }

    /// The profile's collections that could still be rows here, while there is room for one.
    @MainActor private static func collections(_ model: AppModel) -> [TitleCollection] {
        guard let b = model.browse, !b.isKid, case let here = b.collectionRows.ids(.home), here.count < CollectionRows.most else { return [] }
        return b.mine.filter { !$0.items.isEmpty && !here.contains($0.id) }
    }

    var body: some View {
        let look = model.homeArrangement, on = model.arranging, model = model
        ArrangeFoot(nav: nav, on: on, begin: tr("Customize home"), hidden: Self.hidden(model), changed: true) {
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { model.arranging.toggle() }
        } reset: {
            model.arrangeHome { $0 = HomeArrangement.reset($0) }
        } show: { key in
            model.arrangeHome { $0 = HomeArrangement.hide($0, key, false) }
            if key == HomeArrangement.Part.newEpisodes.rawValue, let p = model.active { Task { await model.findNewEpisodes(p) } }
        }
        if on, model.browse?.isKid == false {
            FlowLine(spacing: 10) {
                let mine = Self.collections(model)
                if !mine.isEmpty {
                    let ask = { opener.open(mine.map { c in .init(title: c.name) { put(c) } }) }
                    Button(tr("Add a collection"), systemImage: "text.badge.plus", action: ask).buttonStyle(.setting).background(MenuAnchor(opener: opener)).reached(nav, Self.id("collection"), ask)
                }
                Button(tr("Add Source"), systemImage: "plus", action: model.askForSource).buttonStyle(.setting).reached(nav, Self.id("source"), model.askForSource)
                option("first", tr("Continue Watching at top"), look.continueFirst) { $0 = HomeArrangement.leadWithContinue($0, !look.continueFirst) }
                option("addons", tr("Show addon names"), look.addonNames) { $0 = HomeArrangement.nameAddons($0, !look.addonNames) }
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, -30)
            .transition(.opacity)
        }
    }

    private static func id(_ item: String) -> CardID { CardID(row: "arrange-more", item: item) }

    private func option(_ id: String, _ title: String, _ on: Bool, _ change: @escaping @Sendable (inout JSON.Object) -> Void) -> some View {
        Button(title, systemImage: on ? "checkmark.circle.fill" : "circle") { model.arrangeHome(change) }.buttonStyle(.setting)
            .reached(nav, Self.id(id)) { model.arrangeHome(change) }.accessibilityAddTraits(on ? .isSelected : [])
    }

    private func put(_ c: TitleCollection) {
        guard let b = model.browse else { return }
        do { _ = try b.collectionRows.set(c.id, on: .home, true, known: b.mine.map(\.id)) } catch { return model.center.say(tr("Couldn't save the change. Try again."), bad: true) }
        model.collectionsOnHome()
    }

    /// Everything on Home for the arrow keys, in its order, with its buttons while it is arranged.
    static func lines(_ model: AppModel) -> [CardNav.Line] {
        let look = model.homeArrangement, on = model.arranging, rows = model.home.rows
        func part(_ p: HomeArrangement.Part) -> [CardNav.Line] { on ? [ArrangeTools.line(p.rawValue, [.hide])] : [] }
        let again = ContinueRow.line(model, .titles)
        let top = look.shows(.again) && !again.items.isEmpty ? part(.again) + [again] : []
        let hero: [CardNav.Line] = model.shownHero.isEmpty ? [] : [.init(row: HeroView.row, items: HeroView.buttons + (on ? ["hide"] : []))]
        let news = [NewEpisodesRow.line(model)], first = model.continueLeads
        var out = (first ? top + news : []) + hero + (first ? [] : top + news) + [ServicesRow.line(model)]
        let series = SeriesRow.session(model).map { part(.collections) + [CardNav.Line(row: SeriesRow.row, items: $0.sagas.front.map(\.id))] } ?? []
        let at = model.seriesPlace
        for (i, r) in rows.enumerated() {
            if i == at { out += series }
            out += (on ? [ArrangeTools.line(r.id, RowTools.all(r))] : []) + [.init(row: r.id, items: model.extras.homeMore.items(r).map(\.id))]
        }
        if at >= rows.count { out += series }
        guard !model.homeLoading else { return out }
        out += ArrangeFoot.lines(on: on, hidden: hidden(model).map(\.key), changed: true)
        if on, model.browse?.isKid == false { out.append(.init(row: "arrange-more", items: (collections(model).isEmpty ? [] : ["collection"]) + ["source", "first", "addons"])) }
        return out
    }
}

extension AppModel {
    /// The big picture, unless it is hidden or Home is Stremio's plain one.
    var shownHero: [TitleRef] { curatesHome && homeArrangement.shows(.hero) ? home.hero : [] }
    /// Whether Continue Watching stands over the big picture, or over the rows where there is none.
    var continueLeads: Bool { homeArrangement.continueFirst && !shownHero.isEmpty && (homeArrangement.shows(.again) && !ContinueRow.line(self, .titles).items.isEmpty || !newEpisodes.isEmpty) }
    /// The film series come after the Top 10, or before every row where there is none.
    var seriesPlace: Int {
        let look = homeArrangement
        return home.rows.firstIndex { $0.ranked == true && !look.numerals.contains($0.key ?? $0.id) }.map { $0 + 1 } ?? 0
    }
}
