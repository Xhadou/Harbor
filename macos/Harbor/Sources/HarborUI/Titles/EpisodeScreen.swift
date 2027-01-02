import HarborKit
import SwiftUI

/// One episode's page: its still over the whole width, its story, who is in it and what is said of it (episode-detail.tsx).
struct EpisodeScreen: View {
    let model: AppModel
    let session: BrowseSession
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var it: EpisodeModel
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var writing = false
    @State private var pastHero = false
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth

    init(model: AppModel, session: BrowseSession, ref: EpisodeRef, active: Bool) {
        self.model = model; self.session = session; self.active = active
        _it = State(initialValue: EpisodeModel(ref))
    }

    private var veiled: Bool { model.flag("hideSpoilers") && model.flag("blurEpisodes") && !it.revealed && !it.watched }

    var body: some View {
        let sizes = CardSizes(width: max(viewport.width, 400), windowWidth: windowWidth)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    hero
                    if let o = it.note?.overview ?? it.ref.video.overview, !o.isEmpty {
                        Text(o).font(.system(size: 15)).foregroundStyle(Theme.ink.opacity(0.86)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: 720, alignment: .leading).padding(.horizontal, Theme.pageInset)
                    }
                    if let p = it.page {
                        if !p.people.isEmpty { cast(p.people, sizes).transition(.opacity) }
                        if !p.stills.isEmpty { stills(p.stills, sizes).transition(.opacity) }
                    }
                    if let t = it.talk { TraktSection(model: model, talk: t, reader: CommentReader(model), nav: nav, writing: write).transition(.opacity) }
                }
                // Cells measured for the width before don't hold the page open.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 96)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > $0.containerSize.height * 0.5 } action: { _, past in withAnimation(Motion.quick) { pastHero = past } }
        }
        .background(Theme.canvas)
        .overlay { if it.missing { gone.transition(.opacity) } }
        .overlay(alignment: .top) { TopFade().opacity(pastHero ? 1 : 0) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .holdsKeys($focused, when: active, model: model)
        .onKeyPress(.escape) { if free { model.back(); return .handled }; return .ignored }
        .onKeyPress(.upArrow) { if free { nav.move(dx: 0, dy: -1); return .handled }; return .ignored }
        .onKeyPress(.downArrow) { if free { nav.move(dx: 0, dy: 1); return .handled }; return .ignored }
        .onSideKeys { if free { nav.move(dx: $0, dy: 0); return .handled }; return .ignored }
        .onKeyPress(.return) { if free, nav.press() { return .handled }; return .ignored }
        .onAppear { nav.lines = { [it] in lines(it) }; nav.set(Self.play) }
        .onChange(of: active) { _, on in if on { Task { await it.refresh(model) } } }
        .onChange(of: model.playback == nil) { _, closed in if closed, active { Task { await model.progressSaved(); await it.refresh(model) } } }
        .task { await it.load(model, session) }
    }

    private static let play = CardID(row: "top", item: "play")
    private var free: Bool { !writing && model.desk.dialog == nil }
    /// It isn't out yet, so there are no sources of it either: one button asks for them all the same.
    private var ahead: Bool { EpisodeDates.isUpcoming(it.ref.video.released, session.browsing.clock) }
    private var picksSources: Bool { model.flag("instantPlay") && !ahead }

    private func lines(_ e: EpisodeModel) -> [CardNav.Line] {
        if e.missing { return [.init(row: "gone", items: ["back", "series"])] }
        return [.init(row: "top", items: ["play"] + (picksSources ? ["sources"] : []) + (veiled ? ["reveal"] : [])), .init(row: "cast", items: e.page?.people.map { "\($0.id ?? 0)" } ?? []),
         .init(row: "comments", items: e.talk?.stops(veiled: model.flag("blurComments")) ?? [], columns: 1)]
    }

    private func write(_ on: Bool) {
        writing = on
        guard !on else { return }
        Task { try? await Task.sleep(for: .milliseconds(60)); if !writing, active { focused = true } }
    }

    private func start(list: Bool) {
        let v = it.ref.video, r = SourcesRequest(title: it.ref.title, videoId: v.id, episode: v, startMs: it.resumeMs(model))
        if list { model.showSources(r) } else { model.launch(r) }
    }

    // MARK: Parts

    private var gone: some View {
        VStack(spacing: 14) {
            Text(tr("Episode Not Found")).font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(tr("Episode information is not available")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                ArtAction(id: CardID(row: "gone", item: "back"), nav: nav, title: tr("Go Back"), symbol: "arrow.backward") { model.back() }
                ArtAction(id: CardID(row: "gone", item: "series"), nav: nav, primary: true, title: tr("View Series"), symbol: "tv", action: toSeries)
            }
            .padding(.top, 10)
        }
        .padding(Theme.pageInset).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas)
        .onAppear { nav.set(CardID(row: "gone", item: "series")) }
    }

    /// Back to the show's page, where that is what this was opened from.
    private func toSeries() {
        let under = model.pages.dropLast().last?.page
        if case .title(let t)? = under, t.id == it.ref.title.id { model.back() } else { model.open(it.ref.title) }
    }

    private var hero: some View {
        let height = max(CGFloat(560).fitted, viewport.height * 0.78).rounded(), v = it.ref.video
        let drop = heroDrop(height), tall = height + drop
        return ZStack(alignment: .bottomLeading) {
            RemoteImage(it.art, width: TitleView.backdropWidth, height: tall)
                .frame(minWidth: 0, maxWidth: .infinity).frame(height: tall)
                .hidden(veiled, radius: 26).clipped()
                .heldBack(still: reduceMotion)
                .overlay {
                    HeroShade(curve: HeroShade.long)
                    HeroSideShade()
                }
                .clipped()
                .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1) }
                .underSidebar()
                .allowsHitTesting(false)
                .padding(.bottom, -drop)
            VStack(alignment: .leading, spacing: 0) {
                Text(it.ref.title.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted).lineLimit(1).padding(.bottom, 10)
                Text(it.name).font(.system(size: CGFloat(52).fitted, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(3).minimumScaleFactor(0.7).frame(maxWidth: 860, alignment: .leading)
                    .contentTransition(.opacity)
                FlowLine(spacing: 12) {
                    Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]))
                    if let d = EpisodeText.date(v.released) { Text(ahead ? d : tr("Aired {date}", ["date": d])) }
                    if let n = it.note?.runtime { Text(tr("{n} min", ["n": n])) }
                    if let s = it.score ?? it.note?.vote { Text(verbatim: "\(it.score != nil ? "IMDb" : "TMDB") \(s.formatted(.number.precision(.fractionLength(1))))").foregroundStyle(Theme.ink.opacity(0.86)).transition(.opacity) }
                    if it.watched { Label(tr("Watched"), systemImage: "checkmark").labelStyle(.titleAndIcon) }
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.top, CGFloat(20).fitted)
                EpisodeCountdown(date: v.released, clock: session.browsing.clock).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).padding(.top, 10)
                FlowLine(spacing: CGFloat(12).fitted) {
                    if ahead {
                        ArtAction(id: Self.play, nav: nav, title: ([tr("Upcoming")] + [ReleaseWords.soon(v.released.map { String($0.prefix(10)) }, today: session.browsing.clock.today)].compactMap { $0 }).joined(separator: " · "), symbol: "calendar.badge.clock") { start(list: true) }
                            .help(tr("Not officially released yet. Click to search anyway in case of an early release."))
                    } else {
                        ArtAction(id: Self.play, nav: nav, primary: true, title: it.resumeMs(model) != nil ? tr("Resume") : tr("Play Episode"), symbol: "play.fill") { start(list: false) }
                    }
                    if picksSources { ArtAction(id: CardID(row: "top", item: "sources"), nav: nav, title: tr("Sources"), symbol: "list.bullet") { start(list: true) } }
                    if veiled {
                        ArtAction(id: CardID(row: "top", item: "reveal"), nav: nav, title: tr("Reveal episode artwork"), symbol: "eye") { nav.set(Self.play); withAnimation(Motion.open) { it.revealed = true } }.transition(.opacity)
                    }
                }
                .padding(.top, CGFloat(28).fitted)
            }
            .padding(.horizontal, Theme.pageInset).padding(.bottom, CGFloat(40).fitted)
        }
        .frame(height: height)
        .id("top")
    }

    private func cast(_ people: [CastMember], _ sizes: CardSizes) -> some View {
        let all = people.compactMap { c in c.id.map { PersonRef(number: $0, name: c.name, photo: c.photo, note: c.character) } }
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Guest Stars · {n}", ["n": all.count]))
            Strip(row: "cast", items: all, nav: nav, cell: sizes.person, height: sizes.people, spacing: 20) { p, rect in
                model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo) })
            } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit).panelMenu { PersonMenu(model: model, person: p) { model.open(.person(p)) } } }
        }
        .id("cast")
    }

    private func stills(_ all: [String], _ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Stills"))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(sizes.gridWide), spacing: CardSizes.gridGap), count: sizes.wideColumns), alignment: .leading, spacing: CardSizes.gridGap) {
                ForEach(all, id: \.self) { u in
                    let height = (sizes.gridWide * 9 / 16).rounded()
                    CardPicture(u, width: sizes.gridWide, height: height).frame(width: sizes.gridWide, height: height).hidden(veiled, radius: 20).background(Theme.elevated).clipShape(.rect(cornerRadius: Theme.cardRadius))
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
        .accessibilityHidden(true)
    }
}
