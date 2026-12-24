import HarborKit
import SwiftUI

/// A title's page (detail.tsx): the backdrop with its logo, facts and Play, then the story and,
/// for a show, its seasons and episodes with what was watched said in words under each picture.
/// Opens a page where it was left (use-scroll-memory), as soon as it is long enough for that. Whoever
/// scrolls first keeps the page.
private struct KeepsPlace: ViewModifier {
    let page: String
    /// Without one, a page opens at its top.
    let session: BrowseSession?
    let ready: Bool
    @State private var position = ScrollPosition(edge: .top)
    @State private var length: CGFloat = 0
    @State private var settled = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentOffset.y.rounded()) } action: { _, y in if settled { session?.leftOff[page] = y > 8 ? y : nil } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height - $0.containerSize.height } action: { _, l in length = l }
            .onScrollPhaseChange { _, phase in if phase == .interacting || phase == .tracking { settled = true } }
            .task(id: ready) {
                guard ready else { return }
                guard let at = session?.leftOff[page] else { settled = true; return }
                for _ in 0..<40 where !settled {
                    position.scrollTo(y: min(at, max(0, length)))
                    if length >= at { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                settled = true
            }
    }
}

struct TitleView: View {
    let model: AppModel
    let active: Bool
    @State private var title: TitleModel
    @State private var viewport: CGSize = .zero
    @State private var nav = CardNav()
    @State private var trailer = BackdropTrailer()
    @State private var desk = EpisodesModel()
    @State private var pictures = TitlePictures()
    @State private var trailers: [String] = []
    @State private var trailerPlace = Spot()
    @State private var painted = false
    @FocusState private var focused: Bool

    /// A comment is being written, which has the keyboard then.
    @State private var writing = false
    @State private var pastHero = false
    /// How much of the facts' line the prizes beside it take.
    @State private var cornerWidth: CGFloat = 0
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: BrowseSession? { model.browse }
    private var kid: Bool { model.active?.kid == true }

    init(model: AppModel, ref: TitleRef, active: Bool) {
        self.model = model
        self.active = active
        _title = State(initialValue: TitleModel(ref: ref))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    hero(proxy)
                    bodyContent(proxy)
                }
                // Cells measured for the width before don't hold the page open.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
                .task(id: title.arrived) {
                    // Someone who has been here before finds the page at the episode they are on; whoever scrolls first keeps the page.
                    let pointed = model.pointed(at: title.ref) != nil
                    guard title.arrived, let e = title.opening?.episode,
                          pointed || model.flag("episodeAutoScroll") && (!model.flag("resumeDetailScroll") || session?.leftOff[title.ref.id] == nil) && (title.place != nil || !title.watched.isEmpty),
                          (try? await Task.sleep(for: .milliseconds(650))) != nil, !pastHero, nav.focus == Self.play || nav.focus == nil else { return }
                    withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { proxy.scrollTo(CardID(row: "episodes", item: e.id).key, anchor: .center) }
                }
            }
            .scrollIndicators(.automatic)
            .modifier(KeepsPlace(page: title.ref.id, session: model.flag("resumeDetailScroll") && model.pointed(at: title.ref) == nil ? session : nil, ready: title.arrived))
            .quiets(nav)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > $0.containerSize.height * 0.55 } action: { _, past in
                withAnimation(Motion.quick) { pastHero = past }
            }
        }
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            // Past the picture, words fade out before they reach the back button.
            TopFade()
                .opacity(pastHero ? 1 : 0)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .holdsKeys($focused, when: active && model.trailer == nil, model: model)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if active { Task { await title.wake(model) } } }
        .onChange(of: active) { _, on in if on { Task { await title.refresh(model); Task { await title.readElsewhere(model) }; await title.track(model); await title.readLists(model) } } }
        // A page opened from a link can be here before it is known which services the profile has.
        .onChange(of: [model.extras.sites.letterboxdOn, model.extras.sites.publicMetaState.connected]) { Task { await title.trackSites(model) } }
        .onChange(of: model.playback == nil) { _, closed in if closed && active { Task { await model.progressSaved(); await title.refresh(model) } } }
        .onKeyPress(.escape) { if writing { return .ignored }; if desk.peek.open != nil { desk.peek.close() } else { model.back() }; return .handled }
        .onKeyPress(.upArrow) { if writing { return .ignored }; nav.move(dx: 0, dy: -1); return .handled }
        .onKeyPress(.downArrow) { if writing { return .ignored }; nav.move(dx: 0, dy: 1); return .handled }
        .onSideKeys { writing ? .ignored : side($0) }
        .onKeyPress(.return) { if writing { return .ignored }; if !nav.press() { playMain() }; return .handled }
        .onAppear {
            nav.lines = { [title] in lines(title) }
            nav.onDwell = { [title] id in if id.row == "related", let t = title.related.first(where: { $0.id == id.item }) { model.browse?.rested(on: t) } }
            nav.set(Self.play)
        }
        .task {
            await title.load(model)
            Task { await desk.load(title, model) }
            Task { await pictures.load(title.ref, model) }
            trailers = await model.extras.trailers.candidates(title.ref, meta: title.meta, addonFirst: title.trailersFirst)
        }
        .task(id: title.extras?.makeup) { if let m = title.extras?.makeup { await model.extras.taste.reads(title.ref, as: title.asked, m) } }
        .onChange(of: title.isAnime && !title.ref.isMovie ? desk.began(title) : nil, initial: true) { _, day in title.look(at: day) }
        .task(id: title.anime != nil && desk.ready) { await desk.markFillers(title) }
        .onChange(of: title.isAnime) { _, anime in if anime { Task { await desk.turnedOutAnime(title, model) } } }
        .task(id: active && title.meta != nil ? main?.videoId : nil) {
            // A page merely passed through asks for nothing.
            guard active, title.meta != nil, let main, (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            model.lookAhead(main)
        }
    }

    private static let play = CardID(row: "top", item: "play")
    /// Where a button stands; read, never watched: it moves with every step of a scroll.
    private final class Spot { var frame = CGRect.zero }

    private func lines(_ t: TitleModel) -> [CardNav.Line] {
        var top = ["play"]
        if picksSources { top.append("sources") }
        if session != nil, !kid { top.append("save") }
        if !trailers.isEmpty { top.append("trailer") }
        if marksFilm { top.append("watched") }
        if t.standing?.on[.mal] != nil { top.append("mal") }
        if hasMore { top.append("more") }
        if !corner.isEmpty { top.append("awards") }
        return [.init(row: TitleLine.row, items: TitleLine.items(t, scores, model)), .init(row: "top", items: top), .init(row: "services", items: t.services.map { String($0.id) }),
                .init(row: StoryText.id.row, items: t.longStory ? [StoryText.id.item] : []),
                .init(row: SeasonExplorer.row, items: t.ref.isMovie || t.meta == nil ? [] : { $0.count > 1 ? $0.map(\.id) : [] }(desk.shelf(t, model))),
                .init(row: "episodeTools", items: t.ref.isMovie || t.meta == nil || t.seasons.isEmpty ? [] : EpisodesSection.tools(t, desk, model)),
                .init(row: "episodes", items: t.ref.isMovie ? [] : listed(t).map(\.id), columns: desk.columns), .init(row: EpisodePager.row, items: pages(t)),
                .init(row: "crew", items: CrewSection.items(t.extras?.facts?.credits ?? [])),
                .init(row: "cast", items: t.people.first?.number == 0 ? [] : t.people.map(\.id)),
                .init(row: "characters", items: (t.anime?.characters ?? []).map(\.id)), .init(row: "series", items: seriesFilms.map(\.id)),
                .init(row: "related", items: t.related.map(\.id)), .init(row: "relatedAnime", items: relatedAnime.map(\.id))]
            + AwardsSection.lines(t.animeAwards, [], anime: true) + AwardsSection.lines(t.awards, t.places)
            + [.init(row: "facts", items: InformationSection.items(t.facts)), .init(row: "comments", items: stops(t), columns: 1),
               .init(row: LetterboxdModel.panel, items: t.letterboxd?.marks ?? []),
               .init(row: LetterboxdModel.row, items: t.letterboxd?.stops(veiled: model.flag("blurComments"), language: model.language) ?? [], columns: 1)]
    }

    private func listed(_ t: TitleModel) -> [EpisodeItem] {
        desk.finds ? desk.found(t) : desk.shown(everyone(t), t)
    }

    private func everyone(_ t: TitleModel) -> [EpisodeItem] { desk.items(t, newest: !desk.isReordered && !kid && model.setting("episodeSort")?.string == "newest") }

    private func pages(_ t: TitleModel) -> [String] {
        guard desk.inPages, !t.ref.isMovie else { return [] }
        let all = everyone(t)
        return all.count > EpisodePages.size ? EpisodePager.items(desk.page(all, t), all.count) : []
    }

    private func stops(_ t: TitleModel) -> [String] {
        t.talk?.stops(veiled: model.flag("blurComments")) ?? t.threads?.stops(veiled: model.flag("anilistBlurComments")) ?? []
    }

    /// The page takes the keyboard back once nothing is being written.
    private func write(_ on: Bool) {
        writing = on
        guard !on else { return }
        Task { try? await Task.sleep(for: .milliseconds(60)); if !writing, active { focused = true } }
    }

    /// Left and right step along a row; among episodes under each other, to the season before or after.
    private func side(_ by: Int) -> KeyPress.Result {
        guard nav.focus?.row == "episodes", desk.columns == 1, !desk.searching else { nav.move(dx: by, dy: 0); return .handled }
        if let g = desk.beside(by, title) {
            desk.pick(g, title)
            nav.set(listed(title).first.map { CardID(row: "episodes", item: $0.id) })
        }
        return .handled
    }

    // MARK: Hero

    static let backdropWidth: CGFloat = 1600

    private func hero(_ proxy: ScrollViewProxy) -> some View {
        let height = max(CGFloat(600).fitted, viewport.height * 0.78).rounded()
        let t = title.ref
        return ZStack(alignment: .bottomLeading) {
            ZStack {
                // A wash of the poster's colours until the picture is there, and no longer: so large a blur is dear.
                if !painted {
                    RemoteImage(t.poster, width: 200, height: 300)
                        .frame(minWidth: 0, maxWidth: .infinity).frame(height: height)
                        .blur(radius: 48).opacity(0.6).clipped()
                }
                RemoteImage(heroArt(seasonArt ?? pictures.now ?? t.backdrop, full: model.flag("heroFullQuality")), width: Self.backdropWidth, height: height) { Task { try? await Task.sleep(for: .milliseconds(400)); painted = true } }
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: height).clipped()
                    .id(seasonArt ?? pictures.now ?? "").transition(.opacity)
                    .task(id: active && !trailer.showing && !reduceMotion && seasonArt == nil ? pictures.all : []) { if active, !trailer.showing, !reduceMotion, seasonArt == nil { await pictures.turn() } }
                BackdropReel(trailer: trailer).frame(height: height)
                HeroShade()
            }
            .frame(height: height)
            .clipped()
            .underSidebar()
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.85), location: 0), .init(color: Theme.canvas.opacity(0.35), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .modifier(FilmMenu(model: model, session: title.ref.isMovie ? session : nil, title: t))
                .underSidebar()
            VStack(alignment: .leading, spacing: 0) {
                if let line = title.extras?.tagline {
                    Text(line).font(.system(size: 13, weight: .medium)).textCase(.uppercase).tracking(2.6).foregroundStyle(Theme.inkSubtle)
                        .lineLimit(2).frame(maxWidth: 720, alignment: .leading).padding(.bottom, 16).transition(.opacity)
                }
                TitlePlate(title: t)
                TitleLine(model: model, title: title, nav: nav, scores: scores) { withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { proxy.scrollTo("episodes", anchor: .top) } }
                    .padding(.trailing, viewport.width >= 860 && !corner.isEmpty ? cornerWidth + 24 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, CGFloat(24).fitted)
                    .overlay(alignment: .bottomTrailing) {
                        if viewport.width >= 860, let first = corner.first {
                            AwardsCorner(awards: corner, anime: first.prize.isAnime, id: CardID(row: "top", item: "awards"), nav: nav) {
                                withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { proxy.scrollTo(AwardsSection.top(anime: first.prize.isAnime), anchor: UnitPoint(x: 0, y: 0.15)) }
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cornerWidth = $0 }
                            .offset(y: 14)
                            .transition(.opacity)
                        }
                    }
                if let ahead, !ahead.isEmpty { ReleaseLines(releases: ahead, today: today).padding(.top, 16).transition(.opacity) }
                actions.padding(.top, CGFloat(32).fitted)
                HeldNote(model: model, title: title.ref).padding(.top, 18)
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, CGFloat(56).fitted)
        }
        .frame(height: height)
        // A hairline of artwork shows along the bottom edge otherwise; cover it.
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
        .overlay(alignment: .bottomTrailing) {
            TrailerSoundButton(model: model, trailer: trailer, title: t, place: .title).padding(.trailing, Theme.pageInset).padding(.bottom, 56)
        }
        .runsTrailer(trailer, .title, model: model, title: t, meta: title.meta,
                     wanted: model.settings?["detailTrailerAutoplay"]?.bool == true && active && !model.playerCovers && !model.docked && model.trailer == nil)
        .modifier(ScrollUpTrailer(on: model.settings?["scrollUpTrailer"]?.bool == true && active && !trailers.isEmpty && !model.playerCovers && model.trailer == nil, open: watchTrailer))
        .id("top")
    }

    private var seasonArt: String? { title.seasonEntry?.meta.background }

    /// An anime's own prizes come before the others.
    private var corner: [TitleAward] { title.animeAwards.isEmpty ? TitleAward.forCorner(title.awards) : title.animeAwards }

    private var today: String { session?.browsing.clock.today ?? "" }
    private var ahead: [ReleaseDates.Release]? { title.extras?.dates?.ahead(today: today) }
    private var upcoming: Bool {
        guard title.meta != nil else { return false }
        return title.extras?.dates?.isUpcoming(today: today) ?? ReleaseDates.isUpcoming(year: title.meta?.releaseInfo ?? title.ref.releaseInfo, today: today)
    }
    private var hasMore: Bool { session != nil && !kid && title.meta != nil }

    /// The scores the profile shows on title pages, of those there are.
    private var scores: [TitleScore] {
        guard !kid else { return [] }
        let id = title.meta?.id ?? title.ref.id, r = title.ratings
        let head = headScores(id: id, listed: title.meta?.imdbRating ?? (id.hasPrefix("tt") && title.ref.id.hasPrefix("tt") ? title.ref.imdbRating : nil), anime: title.animeScores, omdbImdb: r?.imdb, rt: r?.rtCritics)
        return TitleScore.line(head: head, ratings: r, tmdb: title.extras?.facts?.vote, imdb: title.meta?.imdbId ?? id, movie: title.ref.isMovie, anime: title.isAnime, settings: model.settings)
    }

    /// With words on one line, else pictures alone but for Play, else on as many lines as it takes.
    private var actions: some View {
        GlassEffectContainer(spacing: 0) { ViewThatFits(in: .horizontal) {
            HStack(spacing: CGFloat(12).fitted) { buttons }
            HStack(spacing: CGFloat(10).fitted) { buttons }.environment(\.compactActions, true)
            FlowLine(spacing: CGFloat(10).fitted) { buttons }.environment(\.compactActions, true)
        } }
        .animation(Motion.quick, value: title.meta != nil)
        .animation(Motion.quick, value: title.failed)
        .animation(Motion.quick, value: trailers.isEmpty)
        .animation(Motion.quick, value: upcoming)
    }

    @ViewBuilder private var buttons: some View {
        if upcoming {
            ArtAction(id: Self.play, nav: nav, title: ([tr("Upcoming")] + [ReleaseWords.soon(title.extras?.dates?.date, today: today)].compactMap { $0 }).joined(separator: " · "), symbol: "calendar.badge.clock") { playMain() }
                .secondClick { _ in playMain(list: true) }
                .help(tr("Not officially released yet. Click to search anyway in case of an early release."))
                .transition(.opacity)
        } else {
            ArtAction(id: Self.play, nav: nav, primary: true, title: playLabel, symbol: "play.fill") { playMain() }.modifier(PlayModeTip(model: model))
                .secondClick { _ in playMain(list: true) }
                .disabled(title.meta == nil && !title.ref.isMovie)
                .transition(.opacity)
        }
        if picksSources {
            ArtAction(id: CardID(row: "top", item: "sources"), nav: nav, title: tr("Sources"), symbol: "list.bullet") { playMain(list: true) }
                .disabled(title.meta == nil && !title.ref.isMovie)
                .transition(.opacity)
        }
        if let session, !kid {
            let saved = session.isSaved(title.ref)
            ArtAction(id: CardID(row: "top", item: "save"), nav: nav, title: saved ? tr("In Watchlist") : tr("Add to Watchlist"), symbol: saved ? "checkmark" : "plus") { model.save(title.ref, !saved) }
                .help(session.lists.connected.contains(.trakt) ? tr("Synced to Trakt") : tr("Saved locally. Connect Trakt in Settings to sync."))
                .contentTransition(.opacity)
                .animation(Motion.quick, value: saved)
                .panelMenu { CollectionsMenu(model: model, session: session, title: title.ref) }
                .transition(.opacity)
        }
        if !trailers.isEmpty {
            let id = CardID(row: "top", item: "trailer")
            ArtAction(id: id, nav: nav, title: tr("Trailer"), symbol: "movieclapper", action: watchTrailer)
                .modifier(WhenLit(lit: nav.lit(id)) { model.extras.trailers.warm(trailers) })
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { [trailerPlace] in trailerPlace.frame = $0 }
                .transition(.opacity)
        }
        if marksFilm, let m = title.meta {
            ArtAction(id: CardID(row: "top", item: "watched"), nav: nav, title: title.filmWatched ? tr("Watched") : tr("Mark watched"), symbol: title.filmWatched ? "checkmark" : "eye") { toggleFilm(m) }
                .transition(.opacity)
        }
        if title.standing?.on[.mal] != nil { MalButton(model: model, title: title, nav: nav).transition(.opacity) }
        if hasMore { MoreButton(model: model, title: title, nav: nav).transition(.opacity) }
        if title.failed {
            Text(tr("Couldn't load this title.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
        }
    }

    private func watchTrailer() { model.showTrailer(TrailerRequest(title: title.ref, ids: trailers, origin: trailerPlace.frame)) }

    private var playLabel: String {
        if model.extras.party.shared { return tr("Play Together") }
        if title.ref.isMovie {
            return title.resumeMs(title.ref.id) != nil ? tr("Resume") : tr("Play")
        }
        guard let o = title.opening else { return tr("Play") }
        let s = o.episode.season, e = o.episode.episode
        return title.resumeMs(o.episode.id) != nil ? tr("Resume S{s}:E{e}", ["s": s, "e": e]) : tr("Play S{s}:E{e}", ["s": s, "e": e])
    }

    /// The list has a button of its own where Play doesn't open it.
    private var picksSources: Bool { model.flag("instantPlay") }
    private var marksFilm: Bool { !kid && title.ref.isMovie && title.meta != nil && model.flag("showWatchedButton") }

    private func playMain(list: Bool = false) { if let main { start(main, list: list) } }

    /// What Play starts.
    private var main: SourcesRequest? {
        if title.ref.isMovie { return SourcesRequest(title: title.ref, videoId: title.meta?.id ?? title.ref.id, startMs: title.resumeMs(title.ref.id)) }
        if let o = title.opening { return request(o.episode) }
        // Not out yet, and no episode listed: its first one, should it be early.
        return title.meta.map { m in m.videos.first.map(request) ?? SourcesRequest(title: title.ref, videoId: "\(m.id):1:1") }
    }

    private func request(_ v: Video) -> SourcesRequest { SourcesRequest(title: title.ref, videoId: v.id, episode: v, startMs: title.resumeMs(v.id)) }

    private func play(_ v: Video, list: Bool = false) {
        start(request(v), list: list)
    }

    private func start(_ r: SourcesRequest, list: Bool) {
        if list { model.showSources(r) } else { model.launch(r) }
    }

    // MARK: Body

    private func bodyContent(_ proxy: ScrollViewProxy) -> some View {
        let sizes = CardSizes(width: max(viewport.width, 400), windowWidth: windowWidth)
        return VStack(alignment: .leading, spacing: 44) {
            story
            if !title.ref.isMovie, title.meta != nil, !title.seasons.isEmpty {
                EpisodesSection(model: model, title: title, desk: desk, nav: nav, sizes: sizes, width: viewport.width, page: viewport.height, proxy: proxy, play: { play($0, list: $1) }, writing: write)
            }
            if !title.ref.isMovie, title.arrived, title.seasons.isEmpty { NoEpisodes { await title.askAgain(model) }.transition(.opacity) }
            if let next = title.anime?.next { AiringBanner(next: next, model: kid ? nil : model, title: title.ref).transition(.opacity) }
            if let c = title.extras?.facts?.credits, !c.isEmpty { CrewSection(model: model, credits: c, nav: nav).transition(.opacity) }
            cast(sizes)
            if let c = title.anime?.characters, !c.isEmpty { CharacterRow(characters: c, sizes: sizes, nav: nav).transition(.opacity) }
            if !seriesFilms.isEmpty, let s = title.series {
                TitleRow(model: model, session: session, nav: nav, row: "series", title: s.name, items: seriesFilms, sizes: sizes,
                         all: kid ? nil : { model.open(.saga(Saga(id: s.id, name: s.name, backdrop: s.backdrop, count: s.parts.count)), from: nil) })
                    .transition(.opacity)
            }
            if !title.related.isEmpty {
                TitleRow(model: model, session: session, nav: nav, row: "related", title: kid ? tr("More to explore") : tr("More like this"), items: title.related, sizes: sizes, captions: whys, hints: title.reasons.compactMapValues(\.detail)).transition(.opacity)
            }
            if !relatedAnime.isEmpty {
                TitleRow(model: model, session: session, nav: nav, row: "relatedAnime", title: tr("Related Anime"), items: relatedAnime, sizes: sizes, captions: relatedWords, badges: relations, corners: upcomingRelated).transition(.opacity)
            }
            if !title.animeAwards.isEmpty {
                AwardsSection(model: model, title: tr("Anime Awards & Recognition"), awards: title.animeAwards, anime: true, wide: viewport.width >= 1040, nav: nav).transition(.opacity)
            }
            if !title.awards.isEmpty || !title.places.isEmpty {
                AwardsSection(model: model, title: tr("Awards & Recognition"), awards: title.awards, places: title.places, wide: viewport.width >= 1040, nav: nav).transition(.opacity)
            }
            if let names = title.anime?.names(besides: title.ref.name), !names.isEmpty { NamesSection(names: names).transition(.opacity) }
            if let f = title.extras?.facts, !title.facts.isEmpty { InformationSection(model: model, title: title.ref.name, kind: f.kind, lines: title.facts, nav: nav).transition(.opacity) }
            if let w = title.anime?.watching, !w.isEmpty { WatchingSection(shares: w).transition(.opacity) }
            if let t = title.talk { TraktSection(model: model, talk: t, reader: CommentReader(model), nav: nav, writing: write).transition(.opacity) }
            if let t = title.threads { AniListSection(model: model, talk: t, reader: CommentReader(model), nav: nav, writing: write).transition(.opacity) }
            if let l = title.letterboxd { LetterboxdSection(model: model, film: l, reader: CommentReader(model), nav: nav).transition(.opacity) }
            if !kid, let session, !session.hasKey, title.meta != nil {
                Text(tr("With a TMDB key, this page also has photos of the cast, their other work, and titles like this one."))
                    .font(Typeface.body).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 96)
    }

    /// What it is about, with where it streams beside it, or under it in a narrow window.
    @ViewBuilder private var story: some View {
        let words = title.story, wide = viewport.width >= 1040 && !words.isEmpty
        if !words.isEmpty || !title.services.isEmpty {
            (wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 56)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))) {
                if !words.isEmpty {
                    StoryText(words: words, nav: nav) { [title] in title.longStory = $0 }.frame(maxWidth: 720, alignment: .leading)
                }
                if !title.services.isEmpty { WatchOnRow(model: model, services: title.services, nav: nav).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity) }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private var relatedAnime: [TitleRef] { (title.anime?.related ?? []).map { TitleRef($0.meta) } }
    private func ofRelated(_ words: (AnimeDetails.Related) -> String?) -> [String: String] {
        Dictionary((title.anime?.related ?? []).compactMap { r in words(r).map { (r.id, $0) } }) { a, _ in a }
    }
    /// "Sequel" on the poster, "Upcoming" beside it, "Movie · 2020 · ★ 8.1" under it.
    private var relations: [String: String] { ofRelated { Words.current.text($0.relation) } }
    private var upcomingRelated: [String: String] { ofRelated { $0.upcoming ? tr("Upcoming") : nil } }
    private var relatedWords: [String: String] {
        ofRelated { r in [r.format.map { Words.current.text($0) }, r.meta.releaseInfo, r.meta.imdbRating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: " · ") }
    }

    /// "Shares 5 crew", "Same source"
    private var whys: [String: String] {
        title.reasons.mapValues { r in switch r.why { case .source: tr("Same source"); case .crew(let n): tr("Shares {n} crew", ["n": n]) } }
    }

    /// The others of its series: the page's own film is left out.
    private var seriesFilms: [TitleRef] { title.series?.parts.filter { !own($0) }.map(TitleRef.init) ?? [] }
    private func own(_ m: Meta) -> Bool {
        let ids = Set([title.asked, title.ref.id, title.meta?.id, title.meta?.imdbId, title.extras?.tmdbId].compactMap { $0 })
        return ids.contains(m.id) || m.imdbId.map(ids.contains) == true
    }

    /// Who is in it. Without TMDB they are names alone, and lead nowhere.
    @ViewBuilder private func cast(_ sizes: CardSizes) -> some View {
        if let first = title.people.first {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Cast · {n}", ["n": title.people.count]))
                if first.number == 0 {
                    Text(title.people.map(\.name).joined(separator: " · ")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
                } else {
                    Strip(row: "cast", items: title.people, nav: nav, cell: sizes.person, height: sizes.people, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo) })
                    } card: { p, _, lit in
                        PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit).panelMenu { PersonMenu(model: model, person: p) { model.open(.person(p)) } }
                    }
                }
            }
            .id("cast")
            .transition(.opacity)
        }
    }

    private func toggleFilm(_ m: Meta) {
        Task {
            let on = !title.filmWatched
            if await model.setWatched(m, video: nil, on: on) { withAnimation(Motion.quick) { title.filmWatched = on } }
        }
    }
}

/// A film's own menu under the right button on its picture; an ordinary page's has the page's.
private struct FilmMenu: ViewModifier {
    let model: AppModel
    let session: BrowseSession?
    let title: TitleRef
    func body(content: Content) -> some View {
        if let session { content.panelMenu { TitleMenu(model: model, session: session, title: title) } } else { content }
    }
}

/// Does something each time the pointer or the keys come to a button.
private struct WhenLit: ViewModifier {
    let lit: Lit
    let act: () -> Void
    init(lit: Lit, _ act: @escaping () -> Void) { self.lit = lit; self.act = act }
    func body(content: Content) -> some View { content.onChange(of: lit.on) { _, on in if on { act() } } }
}

/// The way back where there is no sidebar: over a film that failed, and in a room.
struct BackButton: View {
    let action: () -> Void
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        ChromeButton(symbol: "chevron.backward", label: tr("common.back"), action: action)
            .padding(.leading, direction == .rightToLeft ? 16 : Chrome.afterLights)
            .padding(.top, 12 + Chrome.shared.bar)
            .keyboardShortcut("[", modifiers: .command)
    }
}
