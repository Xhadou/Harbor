import HarborKit
import SwiftUI

/// A show's episodes: the heading with its season, search and the rest, then the list, a strip or a grid.
struct EpisodesSection: View {
    let model: AppModel
    let title: TitleModel
    let desk: EpisodesModel
    let nav: CardNav
    let sizes: CardSizes
    let width: CGFloat
    /// The page's height.
    let page: CGFloat
    let proxy: ScrollViewProxy
    let play: (Video, Bool) -> Void
    /// A field has the keyboard, or has let go of it.
    let writing: (Bool) -> Void
    @State private var opener = MenuOpener()

    private var kid: Bool { model.active?.kid == true }
    private var layout: EpisodesModel.Layout { kid ? .list : model.setting("episodeLayout")?.string.flatMap(EpisodesModel.Layout.init) ?? .list }
    private var newest: Bool { !desk.isReordered && model.setting("episodeSort")?.string == "newest" }
    private var scale: CGFloat { min(max(CGFloat(model.setting("episodeCardScale")?.looseDouble ?? 1), 1), 1.45) }
    private var columns: Int { max(1, Int((CGFloat(sizes.wideColumns) / scale).rounded())) }

    static func tools(_ title: TitleModel, _ desk: EpisodesModel, _ model: AppModel) -> [String] {
        let kid = model.active?.kid == true
        return (kid ? [] : ["search"]) + (hasMenu(title, desk) ? ["season"] : []) + (hides(desk, model) ? ["hidden"] : []) + (model.canDownload ? ["download"] : []) + (kid ? [] : ["more"])
    }
    private static func hides(_ desk: EpisodesModel, _ model: AppModel) -> Bool { model.active?.kid != true && !desk.hidden.isEmpty }
    private static func hasMenu(_ title: TitleModel, _ desk: EpisodesModel) -> Bool { !desk.arcs.isEmpty || !desk.kinds.isEmpty || desk.groups(title).count > 1 }

    var body: some View {
        let group = desk.group(title), finding = desk.finds
        let _ = (desk.columns = finding || layout == .list ? 1 : layout == .grid ? columns : nil)
        let _ = (desk.inPages = layout == .grid && !finding, desk.newestFirst = newest)
        let shelf = desk.shelf(title, model)
        VStack(alignment: .leading, spacing: 8) {
            if shelf.count > 1 {
                SeasonExplorer(model: model, title: title, desk: desk, nav: nav, seasons: shelf, width: width, proxy: proxy).id(SeasonExplorer.row).padding(.bottom, 36).transition(.opacity)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { heading; Spacer(minLength: 24); tools }
                VStack(alignment: .leading, spacing: 14) { heading; tools }
            }
            .padding(.horizontal, Theme.pageInset)
            if desk.searching {
                EpisodeSearch(desk: desk, ai: model.browse?.ai, ask: { desk.ask(title) }, writing: writing) { nav.set(desk.found(title).first.map { CardID(row: "episodes", item: $0.id) }) }
                    .padding(.horizontal, Theme.pageInset).padding(.top, 8)
                    .task { await desk.gather(title) }
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
            if finding { results.transition(.opacity) } else {
                let items = desk.items(title, newest: newest)
                Text(desk.groups(title).first { $0.group == group }?.note ?? episodeCount(items.count))
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset).padding(.bottom, 8)
                    .contentTransition(.opacity)
                let shown = desk.shown(items, title), page = desk.page(items, title)
                list(shown).id("\(group) \(layout) \(newest) \(desk.inPages ? page : 0)").transition(.opacity)
                if desk.inPages, items.count > EpisodePages.size {
                    EpisodePager(page: page, total: items.count, last: items.map(\.number).max() ?? 1, nav: nav, turn: { turn($0) }, find: { find($0, items) }, writing: writing)
                        .padding(.horizontal, Theme.pageInset).padding(.top, 14).id(EpisodePager.row).transition(.opacity)
                }
            }
        }
        .overlay {
            if !kid, layout != .list, !finding { EpisodePeekLayer(model: model, title: title, peek: desk.peek, page: page, deeds: deeds) }
        }
        .zIndex(1)
        .onChange(of: model.flag("episodeHiding"), initial: true) { _, on in desk.hidesSome = on }
        .onDisappear { desk.peek.close() }
        .task(id: title.season) {
            guard !kid else { return }
            desk.need(season: title.season, of: title)
            if title.seasonPicked { await title.readLists(model) }
        }
    }

    // MARK: Heading

    private var heading: some View { Text(tr("Episodes")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize() }

    private var tools: some View {
        HStack(spacing: 10) {
            if !kid {
                let id = CardID(row: "episodeTools", item: "search")
                let press = { withAnimation(Motion.open) { desk.searching.toggle() }; if !desk.searching { writing(false) } }
                let _ = nav.pressing(id, press)
                RoundButton(id: id, nav: nav, symbol: desk.searching ? "xmark" : "magnifyingglass", label: desk.searching ? tr("Clear search") : tr("Search episodes"), press: press)
            }
            if Self.hasMenu(title, desk) { stepper.transition(.opacity) }
            if Self.hides(desk, model) {
                let id = CardID(row: "episodeTools", item: "hidden"), on = desk.showsHidden, press = { withAnimation(Motion.quick) { desk.showsHidden.toggle() } }
                let _ = nav.pressing(id, press)
                HiddenButton(id: id, nav: nav, count: desk.hidden.count, on: on, press: press).transition(.opacity)
            }
            if model.canDownload {
                let auto = model.extras.autoDownloads[title.ref.id] != nil
                RoundMenu(id: CardID(row: "episodeTools", item: "download"), nav: nav, symbol: auto ? "arrow.down.circle.fill" : "arrow.down.to.line", label: auto ? tr("Automatic downloads enabled") : tr("Download")) {
                    model.seasonDownloads(title.ref, desk.items(title, newest: false).map(\.video))
                }
            }
            if !kid { RoundMenu(id: CardID(row: "episodeTools", item: "more"), nav: nav, symbol: "ellipsis", label: tr("More actions")) { more } }
        }
        .id("episodeTools")
    }

    /// The season before, all of them in a menu, and the one after.
    private var stepper: some View {
        let all = desk.groups(title), now = all.first { $0.group == desk.group(title) }
        let id = CardID(row: "episodeTools", item: "season"), open = { opener.open(seasons) }
        let _ = nav.pressing(id, open)
        let tall = CGFloat(38).fitted
        func arrow(_ symbol: String, _ by: Int, _ label: String) -> some View {
            Button { step(by) } label: { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: tall * 0.9, height: tall).contentShape(Rectangle()) }
                .disabled(desk.beside(by, title) == nil).help(label).accessibilityLabel(label)
        }
        return HStack(spacing: 0) {
            if all.count > 1 { arrow("chevron.backward", -1, tr("Previous season")) }
            Button(action: open) {
                HStack(spacing: 8) {
                    Text(now?.name ?? tr("Seasons")).lineLimit(1).frame(maxWidth: 220 * PageFit.shared.scale).fixedSize(horizontal: true, vertical: false).contentTransition(.opacity)
                    if let p = now?.pill { Text(p).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 6).frame(height: 18).background(Theme.fill, in: .rect(cornerRadius: 5)).fixedSize() }
                    if now?.isNew == true { EpisodeTag(tr("New")) } else if all.contains(where: \.isNew) { Circle().fill(Theme.ink).frame(width: 6, height: 6).accessibilityLabel(tr("New")) }
                    Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.inkMuted)
                }
                .font(.system(size: 13.5, weight: .medium)).padding(.horizontal, all.count > 1 ? 4 : 16).frame(height: tall).contentShape(Rectangle())
            }
            .background(MenuAnchor(opener: opener))
            if all.count > 1 { arrow("chevron.forward", 1, tr("Next season")) }
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .capsule)
        .lift(nav.lit(id).on, width: 200)
        .onHover { nav.hover(id, $0) }
        .id(id.key)
    }

    private func step(_ by: Int) {
        if let g = desk.beside(by, title) { desk.pick(g, title) }
    }

    private static func name(_ k: TvdbOrder.Kind) -> String {
        switch k {
        case .aired: tr("Aired Order")
        case .dvd: tr("DVD Order")
        case .absolute: tr("Absolute Order")
        case .tvdbabsolute: tr("TVDB Absolute Order")
        case .alternate: tr("Alternate Order")
        case .regional: tr("Regional Order")
        }
    }

    private var seasons: [MenuButton.MenuItem] {
        var out: [MenuButton.MenuItem] = []
        if !desk.arcs.isEmpty {
            out += [.init(title: tr("Seasons"), on: !desk.byArc) { withAnimation(Motion.quick) { desk.byArc = false } }, .init(title: tr("Arcs"), on: desk.byArc) { withAnimation(Motion.quick) { desk.byArc = true } }, .line]
        }
        if !desk.kinds.isEmpty, !desk.byArc {
            out += desk.kinds.map { k in .init(title: Self.name(k.kind), on: desk.isPicked(k.kind, model)) { desk.pick(k.kind, title, model) } }
            if model.browse?.hasKey == true { out.append(.init(title: "TMDB", on: desk.isPicked(nil, model)) { desk.pick(nil, title, model) }) }
            out.append(.line)
        }
        let all = desk.groups(title), now = desk.group(title), extras = all.filter(\.special)
        func line(_ g: EpisodesModel.GroupItem) -> MenuButton.MenuItem { .init(title: g.name, on: g.group == now, note: [g.pill, g.note].compactMap { $0 }.joined(separator: " · "), tag: g.tag) { desk.pick(g.group, title) } }
        out += all.filter { !$0.special }.map(line)
        // What is announced has a page and no episodes yet.
        let ahead = desk.byArc ? [] : FranchiseEntry.ahead(title.franchise)
        out += ahead.map { e in .init(title: e.meta.name, note: e.meta.releaseInfo ?? tr("TBA"), tag: tr("Upcoming")) { model.open(TitleRef(e.meta)) } }
        if !extras.isEmpty {
            out.append(.line)
            // TheTVDB's extras are many, and seldom what is looked for.
            if desk.order != nil, !desk.byArc { out.append(.init(title: tr("Movies & Specials"), children: extras.map(line))) } else { out += extras.map(line) }
        }
        return out
    }

    /// Layout, order, marking the season, a random episode (mac-episodes-more.tsx).
    private var more: [MenuButton.MenuItem] {
        let names: [(EpisodesModel.Layout, String)] = [(.list, tr("List view")), (.strip, tr("Horizontal view")), (.grid, tr("Grid view"))]
        var out: [MenuButton.MenuItem] = names.map { l, name in .init(title: name, on: l == layout) { withAnimation(Motion.open) { model.change("episodeLayout", .string(l.rawValue)) } } }
        out.append(.line)
        if !desk.isReordered {
            out += [("oldest", tr("Oldest")), ("newest", tr("Newest"))].map { key, name in .init(title: name, on: (key == "newest") == newest) { withAnimation(Motion.quick) { model.change("episodeSort", .string(key)) } } }
            out.append(.line)
            let season = desk.out(title), all = !season.isEmpty && season.allSatisfy { title.watched.contains("\($0.season):\($0.episode)") }
            if !season.isEmpty { out.append(.init(title: all ? tr("Mark season as unwatched") : tr("Mark season as watched")) { desk.mark(season, !all, title, model) }) }
        }
        out.append(.init(title: tr("Play a random episode")) { if let v = EpisodeRules.random(title.meta?.videos ?? [], now: nowMs()) { play(v, false) } })
        return out
    }

    // MARK: Episodes

    @ViewBuilder private func list(_ items: [EpisodeItem]) -> some View {
        let next = items.first { !title.watched.contains($0.video.key) }?.id
        switch layout {
        case .list:
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(items) { e in row(e, next: e.id == next).onAppear { if !kid { desk.need(e.video) } }.transition(.opacity) }
            }
            .padding(.horizontal, Theme.pageInset - 16) // the rows' own inset, so the stills line up with the heading
        case .strip:
            let cell = min(sizes.wide * scale, sizes.available * 0.86)
            Strip(row: "episodes", items: items, nav: nav, cell: cell, height: EpisodeCard.height(cell, model), spacing: 16) { e, _ in play(e.video, false) } card: { e, _, lit in
                card(e, cell, lit, next: e.id == next)
            }
            .id("episodes")
            .task {
                // The strip begins at the episode the page is on.
                guard let at = title.opening?.episode, items.first?.id != at.id, items.contains(where: { $0.id == at.id }) else { return }
                try? await Task.sleep(for: .milliseconds(220))
                proxy.scrollTo(CardID(row: "episodes", item: at.id).key, anchor: UnitPoint(x: 0.06, y: 0.5))
            }
        case .grid:
            let n = columns, across = max(width - Theme.pageInset * 2, 260), cell = ((across - CGFloat(n - 1) * CardSizes.gridGap) / CGFloat(n)).rounded(.down)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: CardSizes.gridGap, alignment: .top), count: n), alignment: .leading, spacing: 22) {
                ForEach(items) { e in
                    CardButton(id: CardID(row: "episodes", item: e.id), nav: nav, press: { _ in play(e.video, false) }) { lit in card(e, cell, lit, next: e.id == next, dims: true) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private func card(_ e: EpisodeItem, _ cell: CGFloat, _ lit: Bool, next: Bool, dims: Bool = false) -> some View {
        let id = CardID(row: "episodes", item: e.id), seen = title.watched.contains(e.video.key)
        return EpisodeCard(model: model, title: title, item: e, width: cell, lit: lit, next: next, veiled: desk.hidden.contains(e.video.key), deeds: deeds(e), dims: dims)
            .panelMenu { menu(e) }
            .onAppear { desk.need(e.video) }
            .onChange(of: lit) { _, on in
                guard !kid, layout != .list else { return }
                // The keys only lift a card: Return plays it, and what else there is stands on it.
                guard on, !nav.justKeyed else { return desk.peek.leave() }
                // Not over what is hidden for its spoilers: that is uncovered on the card itself first.
                guard !model.mask(watched: seen, next: next).any else { return }
                desk.peek.enter(e) { nav.focus == id ? nav.frames[id.key].map { CGRect(x: $0.minX, y: $0.minY, width: cell, height: $0.height) } : nil }
            }
    }

    private func deeds(_ e: EpisodeItem) -> EpisodeDeeds {
        EpisodeDeeds(play: { play(e.video, false) }, details: kid ? nil : { details(e) }, reviews: kid || !canReview ? nil : { reviews(e) })
    }

    private func turn(_ to: Int) {
        desk.turn(to: to, title)
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { proxy.scrollTo("episodeTools", anchor: UnitPoint(x: 0, y: 0.12)) }
    }

    private func find(_ number: Int, _ items: [EpisodeItem]) {
        guard let i = items.firstIndex(where: { $0.number == number }) else { return }
        desk.turn(to: EpisodePages.page(at: i), title)
        let id = CardID(row: "episodes", item: items[i].id)
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            nav.set(id)
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { proxy.scrollTo(id.key, anchor: .center) }
        }
    }

    private func row(_ e: EpisodeItem, next: Bool, found: Bool = false) -> some View {
        EpisodeListRow(model: model, title: title, item: e, nav: nav, width: width, next: next, veiled: desk.hidden.contains(e.video.key), deeds: { var d = deeds(e); if found { d.reviews = nil }; return d }())
            .panelMenu { menu(e) }
    }

    @ViewBuilder private var results: some View {
        let all = desk.found(title)
        if desk.asksAi, desk.answer == .asking {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Turning(words: [tr("Recalling the season"), tr("Matching moments"), tr("Almost there")], every: 1.4).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 40)
        } else if all.isEmpty {
            Text(desk.gathering ? tr("Loading episodes...") : tr("No episodes match \"{q}\"", ["q": desk.query])).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                .frame(maxWidth: .infinity).padding(.vertical, 40)
        } else {
            if desk.asksAi, desk.answer == .missed { Text(tr("Showing keyword matches instead")).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset).padding(.top, 8) }
            LazyVStack(alignment: .leading, spacing: 0) { ForEach(all) { row($0, next: false, found: true) } }.padding(.horizontal, Theme.pageInset - 16).padding(.top, 8)
        }
    }

    private var imdb: String? { [title.meta?.imdbId, title.meta?.id].compactMap { $0 }.first { $0.hasPrefix("tt") }.map { String($0.prefix { $0 != ":" }) } }
    private var canReview: Bool { imdb != nil }

    private func details(_ e: EpisodeItem) {
        guard let m = title.meta else { return }
        model.open(.episode(EpisodeRef(title: title.ref, video: e.video, meta: m, show: desk.show)), from: nil)
    }

    private func reviews(_ e: EpisodeItem) {
        guard let imdb, let b = model.browse, let m = title.meta, let at = e.video.place else { return }
        Task {
            var ids = title.trackedIds
            if ids == nil { ids = await b.browsing.trackedIds(of: m, facts: title.extras?.facts) }
            guard let work = EpisodeReviews(model.outside, trakt: ids.flatMap { b.lists.lists.traktComments($0, episode: at) }, show: imdb, at: at) else { return }
            let list = ReviewsModel(work)
            model.desk.ask { close in EpisodeReviewsPanel(model: model, list: list, heading: [title.ref.name, "S\(at.season) E\(at.episode)", e.video.label].joined(separator: " · "), close: close) }
        }
    }

    // MARK: Right-click

    @ViewBuilder private func menu(_ e: EpisodeItem) -> some View {
        let v = e.video, seen = title.watched.contains(v.key)
        if model.flag("instantPlay") { Button(tr("Sources")) { play(v, true) } }
        if !kid {
            Button(tr("Episode details")) { details(e) }
            if canReview { Button(tr("Episode reviews")) { reviews(e) } }
            if model.canDownload {
                let d = DownloadPress(model: model, title: title.ref, videoId: v.id, video: v)
                if d.item == nil { Button(tr("Download for offline"), action: d.press) }
            }
            QueueMenuItems(model: model, title: title.ref, video: v)
            PanelRule()
            let own = SeasonEpisode(season: v.season, episode: v.episode)
            if seen { Button(tr("Mark episode as unwatched")) { desk.mark([own], false, title, model) } } else {
                Button(tr("Mark episode as watched")) { desk.mark([own], true, title, model) }
                let upTo = EpisodeRules.upTo(v, in: title.meta?.videos ?? [], now: nowMs())
                if upTo.count > 1 { Button(tr("Mark {count} episodes up to here", ["count": upTo.count])) { desk.mark(upTo, true, title, model) } }
                // One only begun starts from the beginning again.
                if title.part(e) != nil { Button(tr("Mark episode as unwatched")) { desk.mark([own], false, title, model) } }
            }
            if model.flag("episodeHiding") {
                let on = desk.hidden.contains(v.key)
                PanelRule()
                Button(on ? tr("Show episode") : tr("Hide episode")) { desk.hide(v, of: title, !on) }
            }
        }
    }
}

/// How many are hidden, and whether they are shown all the same.
private struct HiddenButton: View {
    let id: CardID
    let nav: CardNav
    let count: Int
    let on: Bool
    let press: () -> Void

    var body: some View {
        let label = on ? tr("Hide hidden episodes") : tr("Show hidden episodes"), tall = CGFloat(38).fitted
        Button(action: press) {
            HStack(spacing: 7) {
                Image(systemName: on ? "eye" : "eye.slash").font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                Text(verbatim: "\(count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
            }
            .foregroundStyle(on ? Theme.canvas : Theme.ink)
            .padding(.horizontal, 13).frame(height: tall)
            .background(Theme.ink.opacity(on ? 0.92 : 0), in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .lift(nav.lit(id).on, width: 90)
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: on)
        .help(label).accessibilityLabel(label).accessibilityValue("\(count)").accessibilityAddTraits(on ? .isSelected : [])
        .id(id.key)
    }
}

/// A round button of glass the keys can stand on.
struct RoundButton: View {
    let id: CardID
    let nav: CardNav
    let symbol: String
    let label: String
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: CGFloat(38).fitted, height: CGFloat(38).fitted).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .lift(nav.lit(id).on, width: 80)
        .onHover { nav.hover(id, $0) }
        .help(label).accessibilityLabel(label)
        .id(id.key)
    }
}

private struct EpisodeSearch: View {
    @Bindable var desk: EpisodesModel
    let ai: AiDesk?
    let ask: () -> Void
    let writing: (Bool) -> Void
    let down: () -> Void
    @FocusState private var on: Bool

    var body: some View {
        HStack(spacing: 10) {
            let words = desk.asksAi ? tr("Ask AI to find an episode by vibe") : tr("Search episodes across all seasons")
            ZStack {
                if desk.asksAi, let ai { MakerMark(maker: AiModel.of(ai.choice.model).maker, size: 18).transition(.opacity) } else {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkSubtle).transition(.opacity)
                }
            }
            .frame(width: 18)
            TextField("", text: $desk.query, prompt: Text(words).foregroundStyle(Theme.inkSubtle))
                .textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(Typeface.lead).focused($on)
                .accessibilityLabel(words)
                .onSubmit { if desk.asksAi { ask(); on = true } }
                .onKeyPress(.downArrow) { leave(); down(); return .handled }
                .onKeyPress(.escape) {
                    if desk.query.isEmpty { withAnimation(Motion.open) { desk.searching = false }; leave() } else { desk.query = "" }
                    return .handled
                }
            if !desk.query.isEmpty {
                Button { desk.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }
                    .buttonStyle(.plain).help(tr("Clear search")).accessibilityLabel(tr("Clear search")).transition(.opacity)
            }
            if let ai, ai.hasKey {
                Button(tr("Ask AI")) { withAnimation(Motion.quick) { desk.asksAi.toggle() }; if desk.asksAi { ask() }; on = true }
                    .buttonStyle(PillButton(on: desk.asksAi)).fixedSize().accessibilityAddTraits(desk.asksAi ? .isSelected : []).transition(.opacity)
            }
        }
        .padding(.horizontal, 14).frame(height: 46).background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
        .animation(Motion.quick, value: desk.query.isEmpty)
        .onChange(of: on) { _, now in writing(now) }
        .task { try? await Task.sleep(for: .milliseconds(80)); on = true }
        .task { await ai?.load() }
        .onDisappear { writing(false) }
    }

    private func leave() { on = false; writing(false) }
}
