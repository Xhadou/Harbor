import HarborKit
import SwiftUI

/// The page of the playlists' films and series: a grid of each, and a series with its episodes.
struct PlaylistFilmsPage: View {
    let model: AppModel
    let live: LiveModel
    @Bindable var shelf: PlaylistFilms
    @State private var nav = CardNav()
    @Environment(\.windowWidth) private var windowWidth
    @State private var width: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { model.pages.isEmpty && !searching && live.form == nil && live.removing == nil && shelf.open == nil }

    var body: some View {
        ZStack {
            if live.known, live.channelSources.isEmpty {
                if live.borrowed { BorrowedNote(model: model, live: live) } else { PlaylistWelcome(live: live) }
            } else if live.known {
                if let s = shelf.open {
                    SeriesPage(model: model, shelf: shelf, series: s).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
                } else {
                    VStack(spacing: 0) { header; content.frame(maxWidth: .infinity, maxHeight: .infinity) }.transition(.opacity)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: shelf.open?.id)
        .animation(Motion.quick, value: shelf.phase)
        .modifier(PlaylistSheets(live: live))
        .onAppear { live.appear(); if live.known { shelf.appear() } }
        .onDisappear { live.disappear(); shelf.disappear() }
        .onChange(of: live.channelSources) { shelf.appear() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeading(title: tr("nav.playlists")) {
                PillPicker(counted: [(.films, tr("Movies"), shelf.library.films.isEmpty ? nil : shelf.library.films.count), (.series, tr("Shows"), shelf.library.series.isEmpty ? nil : shelf.library.series.count)], value: $shelf.tab)
            }
            HStack(spacing: 10) {
                PanelMenu {
                    ForEach(live.channelSources) { s in
                        Toggle(s.name, isOn: Binding(get: { s.id == shelf.activeId }, set: { _ in shelf.select(s.id) }))
                    }
                    if let s = shelf.active, !live.borrowed || s.isLocal { PanelRule(); PlaylistEdits(live: live, source: s) }
                    let others = live.channelSources.filter { $0.id != shelf.activeId && (!live.borrowed || $0.isLocal) }
                    if !others.isEmpty { PanelMenu(tr("Manage")) { ForEach(others) { s in PanelMenu(s.name) { PlaylistEdits(live: live, source: s) } } } }
                    if !live.borrowed { PanelRule(); Button(tr("Add another playlist"), systemImage: "plus") { live.form = PlaylistDraft() } }
                } label: {
                    HStack(spacing: 7) { Text(verbatim: shelf.active?.name ?? tr("No playlist")); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle) }
                }
                .buttonStyle(PillButton(large: true)).fixedSize().accessibilityLabel(tr("Playlist"))
                Button { shelf.load(force: true) } label: { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(PillButton(large: true)).disabled(shelf.refreshing || shelf.phase == .loading).help(tr("Refresh playlist")).accessibilityLabel(tr("Refresh playlist"))
                PageSearchField(prompt: shelf.tab == .films ? tr("Search movies") : tr("Search shows"), text: $shelf.query, focus: $searching).frame(maxWidth: 340)
                    .onSubmit { searching = false }
                    .onExitCommand { if shelf.query.isEmpty { searching = false } else { shelf.query = "" } }
                if let p = shelf.coming, !(shelf.tab == .films ? shelf.library.films : []).isEmpty || shelf.tab == .series && !shelf.library.series.isEmpty {
                    Text(verbatim: Self.words(p, shelf.tab)).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle).lineLimit(1).contentTransition(.numericText()).transition(.opacity)
                }
                if shelf.refreshing { ProgressView().controlSize(.small).transition(.opacity) }
                Spacer(minLength: 0)
            }
            .animation(Motion.quick, value: shelf.refreshing)
            .animation(Motion.quick, value: shelf.coming?.read)
            .padding(.horizontal, Theme.pageInset)
        }
        .padding(.bottom, 14)
    }

    /// "Loaded 4,000 of 21,000 movies..." (playlist-vod.tsx).
    private static func words(_ p: (read: Int, total: Int), _ tab: PlaylistFilms.Tab) -> String {
        let n = ["loaded": p.read.formatted(), "total": max(p.total, p.read).formatted()]
        return tab == .films ? tr("Loaded {loaded} of {total} movies...", n) : tr("Loaded {loaded} of {total} shows...", n)
    }

    @ViewBuilder private var content: some View {
        switch shelf.phase {
        case .loading:
            VStack(spacing: 12) { ProgressView().controlSize(.large); Text(tr("Loading playlist...")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }.transition(.opacity)
        case .failed(let why):
            ScrollView { LiveFailureView(failure: why, retry: { shelf.load(force: true) }) }.transition(.opacity)
        case .ready:
            let n = shelf.tab == .films ? shelf.films.count : shelf.series.count
            Group {
                if n == 0, let p = shelf.coming, shelf.query.isEmpty {
                    VStack(spacing: 12) { ProgressView().controlSize(.large); Text(verbatim: Self.words(p, shelf.tab)).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkMuted) }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if n == 0 { VStack { PageNote(symbol: shelf.tab == .films ? "film" : "tv", title: empty, text: "") }.frame(maxHeight: .infinity) } else { grid(n) }
            }
            .animation(Motion.quick, value: n == 0)
            .modifier(FilmKeys(focused: $focused, active: active, model: model, nav: nav) { if !shelf.query.isEmpty { shelf.query = "" } })
            // Over the keys: what holds them goes with the grid, and the next grid asks for them again.
            .id(shelf.tab).transition(.opacity)
        }
    }

    private var empty: String {
        let q = shelf.query.trimmingCharacters(in: .whitespaces)
        if shelf.tab == .films { return q.isEmpty ? tr("This playlist has no movies. It may be live channels only, or an Xtream login that exposes movies separately.") : tr("No movies match \"{query}\".", ["query": q]) }
        return q.isEmpty ? tr("This playlist has no shows. It may be live channels only, or an Xtream login that exposes shows separately.") : tr("No shows match \"{query}\".", ["query": q])
    }

    private func grid(_ n: Int) -> some View {
        let fit = GridFit(width: width - Theme.pageInset * 2, target: RowFit.target(min: RowFit.posterMin * PageFit.shared.poster, windowWidth: windowWidth)), films = shelf.films, series = shelf.series, isFilms = shelf.tab == .films
        let ids = { (i: Int) in isFilms ? films[i].id : series[i].id }
        let tall = fit.cell * 1.5 + 8 + 40 + 24
        return ScrollView(.vertical) {
            SightGrid(row: "vod", count: n, columns: fit.columns, tall: tall, nav: nav, position: $position, above: 14, id: ids) { i in
                if isFilms {
                    let f = films[i], p = shelf.places[f.id]
                    CardButton(id: CardID(row: "vod", item: f.id), nav: nav, press: { _ in shelf.play(f) }) { lit in
                        VodCard(shelf: shelf, film: true, id: f.id, name: f.title, year: f.year, art: f.art, caption: p.flatMap { $0.isSeen ? tr("Watched") : nil } ?? f.year.map(String.init) ?? f.group, share: p?.share ?? 0, width: fit.cell, lit: lit)
                    }
                    .accessibilityLabel(tr("Play {name}", ["name": f.title]))
                } else {
                    let s = series[i]
                    CardButton(id: CardID(row: "vod", item: s.id), nav: nav, press: { _ in shelf.show(s) }) { lit in
                        VodCard(shelf: shelf, film: false, id: s.id, name: s.title, year: nil, art: s.art, caption: s.xtreamId != nil && s.episodes.isEmpty ? s.group ?? tr("Open to load episodes") : VodWords.episodes(s.episodes.count), share: 0, width: fit.cell, lit: lit)
                    }
                    .accessibilityLabel(s.title)
                }
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, 14).padding(.bottom, 60)
            .background(alignment: .top) { PlaceTop() }
        }
        .scrollPosition($position)
        .quiets(nav)
        .onAppear { lines(n, fit.columns, ids) }
        .onChange(of: fit) { lines(n, fit.columns, ids) }
        .onChange(of: n) { lines(n, fit.columns, ids) }
        .onChange(of: shelf.query) { nav.set(nil); position.scrollTo(edge: .top) }
        .onChange(of: shelf.activeId) { nav.set(nil); position.scrollTo(edge: .top) }
    }

    private func lines(_ n: Int, _ columns: Int, _ id: @escaping (Int) -> String) {
        let all = (0..<n).map(id)
        nav.lines = { [.init(row: "vod", items: all, columns: columns)] }
    }
}

private struct FilmKeys: ViewModifier {
    var focused: FocusState<Bool>.Binding
    let active: Bool
    let model: AppModel
    let nav: CardNav
    let escape: () -> Void

    func body(content: Content) -> some View {
        content
            .holdsKeys(focused, when: active && !model.center.isOpen, model: model)
            .onSideKeys { nav.move(dx: $0, dy: 0); return .handled }
            .onKeyPress(.upArrow) { nav.move(dx: 0, dy: -1); return .handled }
            .onKeyPress(.downArrow) { nav.move(dx: 0, dy: 1); return .handled }
            .onKeyPress(.return) { nav.press() ? .handled : .ignored }
            .onKeyPress(.escape) { escape(); return .handled }
    }
}

enum VodWords {
    static func episodes(_ n: Int) -> String { n == 1 ? tr("{n} episode", ["n": "1"]) : tr("{n} episodes", ["n": n.formatted()]) }
    static func clock(_ s: Int) -> String { s >= 3600 ? "\(s / 3600)h \(s % 3600 / 60)m" : "\(s / 60)m" }
}

/// A film or a series: the playlist's picture until TMDB's poster is there (vod-card.tsx).
private struct VodCard: View {
    let shelf: PlaylistFilms
    let film: Bool
    let id: String
    let name: String
    let year: Int?
    let art: String?
    let caption: String?
    let share: Double
    let width: CGFloat
    let lit: Bool
    @State private var poster: String?

    var body: some View {
        let h = width * 1.5
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.elevated
                if let p = poster ?? art { CardPicture(p, width: width, height: h) } else {
                    Text(verbatim: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.center).lineLimit(4).padding(14)
                }
            }
            .frame(width: width, height: h)
            .overlay(alignment: .bottom) { if share > 0, share < VodPlace.seenAt { OnBar(done: share) } }
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(Typeface.cardTitle).foregroundStyle(Theme.ink)
                Text(verbatim: caption ?? "").font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, height: 40, alignment: .topLeading)
            .belowLift(lit, width: width, height: h)
        }
        .frame(width: width)
        .task(id: id) {
            // A card that is only scrolled past asks nobody.
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil, let p = await shelf.poster(film: film, name, year), !Task.isCancelled else { return }
            withAnimation(Motion.quick) { poster = p }
        }
    }
}

// MARK: A series

private struct SeriesPage: View {
    let model: AppModel
    let shelf: PlaylistFilms
    let series: VodSeries
    @State private var season: Int?
    @State private var nav = CardNav()
    @State private var poster: String?
    @FocusState private var focused: Bool

    private var shown: Int { season ?? shelf.following(series)?.season ?? series.seasons.first ?? 1 }

    var body: some View {
        let seasons = series.seasons, now = shown, list = series.episodes.filter { $0.season == now }
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 26) {
                    head(seasons.count)
                    if seasons.count > 1 {
                        ScrollView(.horizontal) { PillPicker(seasons.map { ($0, tr("Season {n}", ["n": "\($0)"])) }, value: Binding { now } set: { season = $0 }) }.scrollIndicators(.never).followsPick()
                    }
                    if shelf.opening {
                        HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("Loading episodes...")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }.transition(.opacity)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(list) { e in
                                let id = CardID(row: "episodes", item: e.id)
                                Button { shelf.play(e, of: series) } label: { EpisodeLine(episode: e, name: series.name(of: e), art: e.art ?? series.art, place: shelf.places[series.videoId(e)], lit: nav.lit(id)) }
                                    .buttonStyle(.plain)
                                    .onHover { nav.hover(id, $0) }
                                    .onAppear { nav.pressing(id) { shelf.play(e, of: series) } }
                                    .id(e.id)
                            }
                        }
                        .id(now).transition(.opacity)
                    }
                }
                .animation(Motion.quick, value: now)
                .animation(Motion.quick, value: shelf.opening)
                .padding(.horizontal, Theme.pageInset).padding(.top, 72).padding(.bottom, 60)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .quiets(nav)
            .onAppear { lines(list) }
            .onChange(of: list) { _, l in nav.set(nil); lines(l) }
            .onChange(of: nav.target) { _, t in if let t { withAnimation(Motion.quick) { proxy.scrollTo(t.id.item, anchor: .center) } } }
        }
        .holdsKeys($focused, when: model.pages.isEmpty && !model.center.isOpen, model: model)
        .onKeyPress(.upArrow) { nav.move(dx: 0, dy: -1); return .handled }
        .onKeyPress(.downArrow) { nav.move(dx: 0, dy: 1); return .handled }
        .onSideKeys { step in
            if let i = seasons.firstIndex(of: now), seasons.indices.contains(i + step) { season = seasons[i + step] }
            return .handled
        }
        .onKeyPress(.return) {
            if nav.press() { return .handled }
            guard let e = shelf.following(series) else { return .ignored }
            shelf.play(e, of: series)
            return .handled
        }
        .onKeyPress(.escape) { shelf.closeSeries(); return .handled }
        .task(id: series.id) { if let p = await shelf.poster(film: false, series.title, nil) { withAnimation(Motion.quick) { poster = p } } }
    }

    private func lines(_ l: [VodEpisode]) { let ids = l.map(\.id); nav.lines = { [.init(row: "episodes", items: ids, columns: 1)] } }

    private func head(_ seasons: Int) -> some View {
        HStack(alignment: .bottom, spacing: 26) {
            ZStack {
                Theme.elevated
                if let p = poster ?? series.art { CardPicture(p, width: 150, height: 225) }
            }
            .frame(width: 150, height: 225).clipShape(.rect(cornerRadius: Theme.cardRadius))
            VStack(alignment: .leading, spacing: 10) {
                Button { shelf.closeSeries() } label: { Label(tr("Back to library"), systemImage: "chevron.backward") }.buttonStyle(PillButton())
                Text(verbatim: series.title).font(.system(size: 32, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(verbatim: [shelf.opening ? nil : VodWords.episodes(series.episodes.count), seasons > 1 ? tr("{n} seasons", ["n": "\(seasons)"]) : nil, series.group].compactMap { $0 }.joined(separator: " · "))
                    .font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                if let e = shelf.following(series), !shelf.opening {
                    Button { shelf.play(e, of: series) } label: { Label("\(shelf.places[series.videoId(e)]?.resumeMs == nil ? tr("Play") : tr("Resume")) S\(e.season) E\(e.episode)", systemImage: "play.fill") }
                        .buttonStyle(PillButton(on: true, large: true)).padding(.top, 4)
                }
            }
        }
    }
}

private struct EpisodeLine: View {
    let episode: VodEpisode
    /// Nil when the playlist calls it no more than the series.
    let name: String?
    let art: String?
    let place: VodPlace?
    let lit: Lit

    var body: some View {
        let seen = place?.isSeen == true, of = place?.of ?? episode.durationSec.map { Int($0 * 1000) } ?? 0
        HStack(alignment: .top, spacing: 18) {
            ZStack {
                Theme.elevated
                if let art { CardPicture(art, width: 176, height: 99) }
                Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 36, height: 36).background(.black.opacity(0.55), in: .circle).opacity(lit.on ? 1 : 0)
            }
            .frame(width: 176, height: 99)
            .overlay(alignment: .bottom) { if let place, !seen, place.share > 0 { OnBar(done: place.share) } }
            .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: name.map { "\(episode.episode). \($0)" } ?? tr("Episode {n}", ["n": "\(episode.episode)"])).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 5) {
                    if seen { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)); Text(tr("Watched")) }
                    else if let place, place.share > 0 { Text(tr("{time} left", ["time": VodWords.clock((place.of - place.ms) / 1000)])) }
                    else if of > 0 { Text(verbatim: VodWords.clock(of / 1000)) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                if let p = episode.plot { Text(verbatim: p).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(2) }
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(lit.on ? Theme.fillWell : .clear, in: .rect(cornerRadius: 14))
        .contentShape(.rect(cornerRadius: 14))
        .animation(Motion.quick, value: lit.on)
    }
}
