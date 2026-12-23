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
        return (kid ? [] : ["search"]) + (hasMenu(title, desk) ? ["season"] : []) + (model.canDownload ? ["download"] : []) + (kid ? [] : ["more"])
    }
    private static func hasMenu(_ title: TitleModel, _ desk: EpisodesModel) -> Bool { !desk.arcs.isEmpty || !desk.kinds.isEmpty || desk.groups(title).count > 1 }

    var body: some View {
        let group = desk.group(title), finding = desk.finds
        let _ = (desk.columns = finding || layout == .list ? 1 : layout == .grid ? columns : nil)
        VStack(alignment: .leading, spacing: 8) {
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
                Text(desk.groups(title).first { $0.id == group }?.note ?? episodeCount(items.count))
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset).padding(.bottom, 8)
                    .contentTransition(.opacity)
                list(items).id("\(group) \(layout) \(newest)").transition(.opacity)
            }
        }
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
        let all = desk.groups(title), at = all.firstIndex { $0.id == desk.group(title) }, now = at.map { all[$0] }
        let id = CardID(row: "episodeTools", item: "season"), open = { opener.open(seasons) }
        let _ = nav.pressing(id, open)
        let tall = CGFloat(38).fitted
        func arrow(_ symbol: String, _ by: Int, _ label: String) -> some View {
            Button { step(by) } label: { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: tall * 0.9, height: tall).contentShape(Rectangle()) }
                .disabled(at.map { !all.indices.contains($0 + by) } ?? true).help(label).accessibilityLabel(label)
        }
        return HStack(spacing: 0) {
            if all.count > 1 { arrow("chevron.backward", -1, tr("Previous season")) }
            Button(action: open) {
                HStack(spacing: 8) {
                    Text(now?.name ?? tr("Seasons")).lineLimit(1).frame(maxWidth: 220 * PageFit.shared.scale).fixedSize(horizontal: true, vertical: false).contentTransition(.opacity)
                    if let p = now?.pill { Text(p).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 6).frame(height: 18).background(Theme.fill, in: .rect(cornerRadius: 5)).fixedSize() }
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
        let all = desk.groups(title)
        if let i = all.firstIndex(where: { $0.id == desk.group(title) }), all.indices.contains(i + by) { desk.pick(all[i + by].id, title) }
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
        func line(_ g: EpisodesModel.GroupItem) -> MenuButton.MenuItem { .init(title: g.name, on: g.id == now, note: [g.pill, g.note].compactMap { $0 }.joined(separator: " · ")) { desk.pick(g.id, title) } }
        out += all.filter { !$0.special }.map(line)
        if !extras.isEmpty { out += [.line] + extras.map(line) }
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
        if model.flag("episodeHiding"), !desk.hidden.isEmpty {
            out.append(.init(title: desk.showsHidden ? tr("Hide hidden episodes") : tr("Show hidden episodes")) { withAnimation(Motion.quick) { desk.showsHidden.toggle() } })
        }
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
            Strip(row: "episodes", items: items, nav: nav, cell: cell, height: EpisodeCard.height(cell), spacing: 16) { e, _ in play(e.video, false) } card: { e, _, lit in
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
                    CardButton(id: CardID(row: "episodes", item: e.id), nav: nav, press: { _ in play(e.video, false) }) { lit in card(e, cell, lit, next: e.id == next) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private func card(_ e: EpisodeItem, _ cell: CGFloat, _ lit: Bool, next: Bool) -> some View {
        EpisodeCard(model: model, title: title, item: e, width: cell, lit: lit, next: next, veiled: desk.hidden.contains(e.video.key))
            .panelMenu { menu(e) }
            .onAppear { desk.need(e.video) }
    }

    private func row(_ e: EpisodeItem, next: Bool, found: Bool = false) -> some View {
        EpisodeRow(model: model, title: title, item: e, nav: nav, width: width, next: next, veiled: desk.hidden.contains(e.video.key), play: { play(e.video, false) }, details: kid ? nil : { details(e) },
                   reviews: kid || found ? nil : canReview ? { reviews(e) } : nil)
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

// MARK: What an episode says

/// "8.4" with whose it is.
private struct EpisodeScore: View {
    let item: EpisodeItem

    var body: some View {
        if let s = item.score {
            HStack(spacing: 4) {
                if item.imdb { Text(verbatim: "IMDb").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.75)) } else { Image(systemName: "star.fill").font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.75)) }
                Text(verbatim: s.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US")))).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            }
            .padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.55), in: .rect(cornerRadius: 6))
            .accessibilityElement(children: .ignore).accessibilityLabel(item.imdb ? "IMDb" : "TMDB").accessibilityValue(s.formatted())
            .transition(.opacity)
        }
    }
}

/// "Tomorrow", "In 3 days", "In 1d 4h 20m", kept up while it is in sight.
struct EpisodeCountdown: View {
    let date: String?
    let clock: BrowseClock

    var body: some View {
        switch EpisodeDates.countdown(date, clock) {
        case nil: EmptyView()
        case .days(let n): Text(n == 1 ? tr("Tomorrow") : tr("In {n} days", ["n": n]))
        case .time:
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                if case .time(let d, let h, let m) = EpisodeDates.countdown(date, clock) {
                    Text(d > 0 ? tr("In {d}d {h}h {m}m", ["d": d, "h": h, "m": m]) : h > 0 ? tr("In {h}h {m}m", ["h": h, "m": m]) : tr("In {n} min", ["n": m])).monospacedDigit()
                }
            }
        }
    }
}

@MainActor enum EpisodeText {
    static func day(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language)))
    }

    static func date(_ s: String?) -> String? {
        guard let s, let ms = Optional(isoMs(s)), ms > 0 else { return nil }
        // Midnight in Greenwich stands for a day, which is the same everywhere.
        let day = s.contains("T00:00:00")
        return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language), timeZone: day ? .gmt : .current))
    }
}

/// The still with its number, score, how far it was watched, and what hides it.
private struct EpisodeStill: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let size: CGSize
    let lit: Bool
    let hides: Bool
    var minutes = false

    var body: some View {
        let v = item.video, seen = title.watched.contains(v.key), part = title.part(item)
        ZStack {
            CardPicture(episodeStill(v.thumbnail, sharp: model.flag("hdEpisodeImages")) ?? title.ref.backdrop, width: size.width, height: size.height)
                .frame(width: size.width, height: size.height)
                .hidden(hides, radius: 14)
                .background(Theme.elevated)
            VStack {
                HStack { Text(verbatim: "\(v.episode)").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.5), in: .rect(cornerRadius: 6)); Spacer() }
                Spacer()
                HStack(alignment: .bottom) {
                    if model.flag("showEpisodeRating") { EpisodeScore(item: item) }
                    Spacer()
                    if minutes, !seen, let m = item.runtime {
                        Text(tr("{n}m", ["n": m])).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.9)).padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.5), in: .rect(cornerRadius: 6))
                    }
                }
            }
            .padding(8)
            if let p = part, p > 0, !seen { Rectangle().fill(Theme.accent).frame(width: size.width * CGFloat(p), height: 3).frame(width: size.width, height: size.height, alignment: .bottomLeading) }
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: 10))
    }
}

/// In a strip or a grid.
private struct EpisodeCard: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let width: CGFloat
    let lit: Bool
    let next: Bool
    let veiled: Bool

    static func height(_ width: CGFloat) -> CGFloat { (width * 9 / 16).rounded() + 8 + CardSizes.words }

    var body: some View {
        let v = item.video, seen = title.watched.contains(v.key), mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        let height = (width * 9 / 16).rounded(), clock = model.browse?.browsing.clock ?? BrowseClock()
        VStack(alignment: .leading, spacing: 8) {
            EpisodeStill(model: model, title: title, item: item, size: CGSize(width: width, height: height), lit: lit, hides: mask.still, minutes: true).lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                Text(v.label).font(Typeface.cardTitle).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92).hidden(mask.title, radius: 5)
                HStack(spacing: 5) {
                    Text(verbatim: "S\(v.season) E\(v.episode)")
                    if seen { Text(verbatim: "·"); Label(tr("Watched"), systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(Theme.inkMuted) }
                    else if EpisodeDates.isUpcoming(v.released, clock) { Text(verbatim: "·"); EpisodeCountdown(date: v.released, clock: clock).foregroundStyle(Theme.ink.opacity(0.86)) }
                    else if let d = EpisodeText.date(v.released) { Text(verbatim: "·"); Text(d) }
                    if !seen, EpisodeDates.isNew(v.released, clock) { Text(verbatim: "·"); Text(tr("New")).foregroundStyle(Theme.ink) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
        .opacity(veiled ? 0.45 : 1)
    }
}

/// In a list, with its story (series-episode-row.tsx).
private struct EpisodeRow: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let nav: CardNav
    let width: CGFloat
    let next: Bool
    let veiled: Bool
    let play: () -> Void
    let details: (() -> Void)?
    let reviews: (() -> Void)?

    var body: some View {
        let v = item.video, id = CardID(row: "episodes", item: v.id), lit = nav.lit(id).on
        let seen = title.watched.contains(v.key), clock = model.browse?.browsing.clock ?? BrowseClock()
        // Shown while the pointer or the keyboard is on it.
        let mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        // Small enough beside the words in a narrow window, whatever size is asked for.
        let still = (200 * min(max(CGFloat(model.setting("episodeCardScale")?.looseDouble ?? 1), 1), 1.45)).fitted.rounded(), size = CGSize(width: still, height: (still * 0.56).rounded())
        let part = title.part(item)
        let _ = nav.pressing(id, play)
        Button(action: play) {
            HStack(alignment: .top, spacing: CGFloat(20).fitted) {
                EpisodeStill(model: model, title: title, item: item, size: size, lit: lit, hides: mask.still).lift(lit, width: still)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(v.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).hidden(mask.title, radius: 5)
                        if EpisodeDates.isUpcoming(v.released, clock) { tag(tr("Upcoming")) } else if !seen, EpisodeDates.isNew(v.released, clock) { tag(tr("New")) }
                    }
                    FlowLine(spacing: 6) {
                        Text([tr("S{s} E{e}", ["s": v.season, "e": v.episode]), item.runtime.map { tr("{n} min", ["n": $0]) }, EpisodeText.date(v.released)].compactMap { $0 }.joined(separator: " · "))
                        if seen { Text(verbatim: "·"); Label(tr("Watched"), systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(Theme.inkMuted) }
                        else if let p = part, p > 0.01 { Text(verbatim: "·"); Text(tr("{pct}% watched", ["pct": Int((p * 100).rounded())])).foregroundStyle(Theme.inkMuted) }
                    }
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    EpisodeCountdown(date: v.released, clock: clock).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.86))
                    if let o = v.overview, !o.isEmpty, model.flag("showEpisodeDescription") {
                        Text(o).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 2).hidden(mask.words, radius: 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) {
                    // Too narrow for all of them: these two are in the right-click menu as well.
                    if width >= 720 {
                        if let reviews { Aside(symbol: "text.bubble", label: tr("Episode reviews"), shown: lit, press: reviews) }
                        if let details { Aside(symbol: "info.circle", label: tr("Episode details"), shown: lit, press: details) }
                    }
                    DownloadButton(model: model, title: title.ref, videoId: v.id, video: v, shown: lit)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 16).padding(.vertical, CGFloat(18).fitted)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
            .opacity(veiled ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .id(id.key)
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
    }

    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 6).frame(height: 18).background(Theme.fill, in: .rect(cornerRadius: 5)).fixedSize()
    }

    private struct Aside: View {
        let symbol: String
        let label: String
        let shown: Bool
        let press: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: press) { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 38, height: 38).contentShape(Circle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.ink)
                .background { Circle().fill(over ? Theme.fill : .clear) }
                .onHover { over = $0 }
                .opacity(shown || over ? 1 : 0)
                .animation(Motion.quick, value: shown).animation(Motion.quick, value: over)
                .help(label).accessibilityLabel(label)
        }
    }
}
