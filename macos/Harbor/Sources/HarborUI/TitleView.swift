import HarborKit
import SwiftUI

/// What a title page loads, in the TV's order: the details, then where the profile left it and
/// what it has seen, then the episode the page opens on.
@MainActor
@Observable
final class TitleModel {
    var ref: TitleRef
    var meta: Meta?
    var failed = false
    var place: LibItem?
    var watched: Set<String> = []
    var filmWatched = false
    var season = 1
    var opening: Opening?
    /// The page has its episodes and what was watched of them.
    var arrived = false
    var extras: TitleExtras?
    var ratings: TitleRatings?
    /// The film series it is part of.
    var series: TmdbCollection?
    var people: [PersonRef] = []
    var related: [TitleRef] = []
    /// What it won, where critics' lists have it, and an anime's own prizes.
    var awards: [TitleAward] = []
    var places: [CanonPlace] = []
    var animeAwards: [TitleAward] = []
    var anime: AnimeDetails?
    private var animeAsked = false
    /// How it stands on the profile's trackers; nil while none is connected.
    var standing: TitleStanding?
    @ObservationIgnored var trackedIds: TrackedIds?
    @ObservationIgnored var changing: Set<Tracker> = []
    var accolades: [Accolade] = []
    /// The addon's own trailers stand before TMDB's.
    var trailersFirst = false
    /// Settings: partly watched videos pick up where they were left.
    var resumes = true

    init(ref: TitleRef) { self.ref = ref }

    var seasons: [Int] {
        let all = Set((meta?.videos ?? []).map(\.season))
        let main = all.filter { $0 > 0 }.sorted()
        return main + (all.contains(0) ? [0] : [])
    }

    var episodes: [Video] {
        (meta?.videos ?? []).filter { $0.season == season }.sorted { $0.episode < $1.episode }
    }

    var isAnime: Bool { Self.animeId(meta?.id ?? ref.id) || extras?.facts?.isAnime == true }
    private static func animeId(_ id: String) -> Bool { ["kitsu:", "mal:", "anilist:"].contains(where: id.hasPrefix) }

    /// Where it streams: an anime by Kitsu, which knows the services for it, else by TMDB.
    var services: [TitleFacts.Service] {
        if isAnime {
            guard animeAsked else { return [] }
            if let s = anime?.services, !s.isEmpty { return s }
        }
        return extras?.facts?.services ?? []
    }

    func load(_ model: AppModel) async {
        do {
            let m = try await model.meta(ref)
            meta = m
            ref = TitleRef(m).merging(ref)
            if model.browse?.sources(model.addons).strict == true { await sourced(model) }
        } catch {
            failed = meta == nil
        }
        await refresh(model)
        arrived = !ref.isMovie && meta != nil
        await more(model)
        await track(model)
    }

    /// The cast, titles like it, its age rating and scores: what TMDB and the rating services add.
    private func more(_ model: AppModel) async {
        guard let m = meta, let b = model.browse, extras == nil else { return }
        let kid = b.isKid
        if !kid { Task { let r = await b.ratings(m); withAnimation(Motion.quick) { ratings = r } } }
        guard let key = b.tmdbKey else {
            withAnimation(Motion.quick) { people = kid ? [] : m.cast.map { PersonRef(number: 0, name: $0, photo: nil) } }
            if !kid { await honours(m, b) }
            return
        }
        async let found = b.tmdb.extras(key, m, region: b.browsing.options.region, kidsOn: kid ? b.browsing.clock.today : nil, options: b.browsing.options)
        async let part = b.browsing.series(of: m)
        let x = await found
        // Under strict sources the words were chosen already.
        let chosen = b.sources(model.addons)
        if let x, !chosen.strict {
            withAnimation(Motion.quick) {
                if x.translatesOverview { meta?.description = x.overview }
                if x.translatesName, let n = x.name { ref.name = n }
                if let l = x.logo { ref.logo = l } else if x.translatesName, b.browsing.options.art.differs { ref.logo = nil }
            }
        }
        let like = await b.browsing.gate.allowed(x?.related ?? []).map(TitleRef.init)
        withAnimation(Motion.quick) {
            extras = x
            if !kid { people = (x?.cast ?? []).prefix(30).compactMap { c in c.id.map { PersonRef(number: $0, name: c.name, photo: c.photo, note: c.character) } } }
            if !kid, people.isEmpty || (chosen.strict && !chosen.tmdbLeads(.cast) && !m.cast.isEmpty) { people = m.cast.map { PersonRef(number: 0, name: $0, photo: nil) } }
            var seen = Set(people.map(\.id))
            if people.first?.number != 0 { people = people.filter { seen.remove($0.id) != nil } }
            related = like
        }
        async let rest: Void = kid ? () : honours(m, b)
        let s = await part
        if let s, s.parts.count > 1 { withAnimation(Motion.quick) { series = s } }
        await rest
    }

    /// Its prizes and, for an anime, what AniList and Kitsu add.
    private func honours(_ m: Meta, _ b: BrowseSession) async {
        let imdb = (m.imdbId ?? m.id).hasPrefix("tt") ? String((m.imdbId ?? m.id).prefix { $0 != ":" }) : nil
        let year = (m.releaseInfo ?? ref.releaseInfo).flatMap { Int($0.prefix(4)) }, series = !ref.isMovie
        let history = b.extras.history, lists = b.extras.lists
        async let won = history.of(imdb: imdb, title: m.name, year: year, series: series, wikidata: b.wikidata)
        async let listed = lists.places(imdb: imdb ?? "", series: series)
        let said = await lists.accolades(imdb: imdb ?? "")
        withAnimation(Motion.quick) { accolades = said }
        if isAnime {
            let a = await b.browsing.animeDetails(of: m, facts: extras?.facts)
            let theirs = await history.ofAnime([m.name, a?.english, a?.romaji].compactMap { $0 } + (a?.synonyms ?? []), year: year)
            withAnimation(Motion.quick) { anime = a; animeAsked = true; animeAwards = theirs }
        }
        let (w, l) = await (won, listed)
        withAnimation(Motion.quick) { awards = w; places = l }
    }

    /// The page's words and pictures from the sources the profile put first.
    private func sourced(_ model: AppModel) async {
        guard let m = meta, let b = model.browse else { return }
        let x: TitleExtras? = if let key = b.tmdbKey { await b.tmdb.extras(key, m, region: b.browsing.options.region, options: b.browsing.options) } else { nil }
        let s = b.sources(model.addons)
        let now = await s.resolve(m, client: model.client, tmdb: x)
        trailersFirst = !s.tmdbLeads(.trailers)
        withAnimation(Motion.quick) {
            meta = now
            ref.name = now.name
            ref.background = now.background ?? ref.background
            ref.logo = now.logo
        }
    }

    func refresh(_ model: AppModel) async {
        guard let m = meta else { return }
        resumes = model.flag("resumePlayback")
        place = await model.place(of: ref, imdb: m.imdbId)
        let w = await model.watched(m, place: place)
        watched = w.episodes
        filmWatched = w.film
        if !ref.isMovie {
            let ordered = m.videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
            let inProgress = place.flatMap { $0.inProgress(point: model.point(m.id)) ? $0 : nil }
            opening = openingEpisode(ordered, watched: watched, asked: model.asked.flatMap { $0.title == ref.id ? $0.video : nil }, place: inProgress, last: place, now: nowMs())
            season = opening?.episode.season ?? seasons.first ?? 1
        }
    }

    /// Where a film or episode was left, when it is the one asked about and not finished.
    func resumeMs(_ videoId: String) -> Int? {
        guard resumes, let state = place?.state, state.timeOffset > 5_000,
              state.videoId == nil || state.videoId == videoId || ref.isMovie,
              !positionFinished(timeOffset: state.timeOffset, duration: state.duration) else { return nil }
        return state.timeOffset
    }
}

private extension TitleRef {
    /// Details that arrived win; what the card already had fills what they lack. The pictures stay
    /// the card's: the page has grown out of them.
    func merging(_ card: TitleRef) -> TitleRef {
        var t = self
        t.poster = card.poster ?? t.poster
        t.background = card.background ?? t.background
        t.logo = t.logo ?? card.logo
        return t
    }
}

/// A title's page (detail.tsx): the backdrop with its logo, facts and Play, then the story and,
/// for a show, its seasons and episodes with what was watched said in words under each picture.
struct TitleView: View {
    let model: AppModel
    let active: Bool
    @State private var title: TitleModel
    @State private var viewport: CGSize = .zero
    @State private var nav = CardNav()
    @State private var trailer = BackdropTrailer()
    @State private var desk = EpisodeDesk()
    @State private var trailers: [String] = []
    @State private var trailerPlace = CGRect.zero
    @State private var visible = 1.0
    @FocusState private var focused: Bool

    @State private var pastHero = false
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
                    bodyContent
                }
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
                .task(id: title.arrived) {
                    // Someone who has been here before finds the page at the episode they are on; whoever scrolls first keeps the page.
                    guard title.arrived, model.flag("episodeAutoScroll"), let e = title.opening?.episode, title.place != nil || !title.watched.isEmpty,
                          (try? await Task.sleep(for: .milliseconds(650))) != nil, !pastHero, nav.focus == Self.play || nav.focus == nil else { return }
                    withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { proxy.scrollTo(CardID(row: "episodes", item: e.id).key, anchor: .center) }
                }
            }
            .scrollIndicators(.automatic)
            .quiets(nav)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > $0.containerSize.height * 0.55 } action: { _, past in
                withAnimation(Motion.quick) { pastHero = past }
            }
        }
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            // Past the picture, words fade out before they reach the back button.
            LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas, location: 0.7), .init(color: Theme.canvas.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 128)
                .opacity(pastHero ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .holdsKeys($focused, when: active && model.trailer == nil, model: model)
        .onChange(of: active) { _, on in if on { Task { await title.refresh(model); await title.track(model) } } }
        .onChange(of: model.playback == nil) { _, closed in if closed && active { Task { await model.progressSaved(); await title.refresh(model) } } }
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { nav.move(dx: 0, dy: -1); return .handled }
        .onKeyPress(.downArrow) { nav.move(dx: 0, dy: 1); return .handled }
        .onSideKeys(side)
        .onKeyPress(.return) { if !nav.press() { playMain() }; return .handled }
        .onAppear {
            nav.lines = { [title] in lines(title) }
            nav.onDwell = { [title] id in if id.row == "related", let t = title.related.first(where: { $0.id == id.item }) { model.browse?.rested(on: t) } }
            nav.set(Self.play)
        }
        .task {
            await title.load(model)
            Task { await desk.load(title, model) }
            trailers = await model.extras.trailers.candidates(title.ref, meta: title.meta, addonFirst: title.trailersFirst)
        }
    }

    private static let play = CardID(row: "top", item: "play")

    private func lines(_ t: TitleModel) -> [CardNav.Line] {
        var top = ["play"]
        if picksSources { top.append("sources") }
        if session != nil, !kid { top.append("save") }
        if !trailers.isEmpty { top.append("trailer") }
        if marksFilm { top.append("watched") }
        if t.standing?.on[.mal] != nil { top.append("mal") }
        if hasMore { top.append("more") }
        if !corner.isEmpty { top.append("awards") }
        let facts = t.extras?.facts
        return [.init(row: "accolades", items: t.accolades.map(\.id)), .init(row: "top", items: top), .init(row: "services", items: t.services.map { String($0.id) }),
                .init(row: "episodes", items: t.ref.isMovie ? [] : desk.listed(t).map(\.id), columns: 1),
                .init(row: "crew", items: CrewSection.items(facts?.credits ?? [])),
                .init(row: "cast", items: t.people.first?.number == 0 ? [] : t.people.map(\.id)),
                .init(row: "characters", items: (t.anime?.characters ?? []).map(\.id)), .init(row: "series", items: seriesFilms.map(\.id)),
                .init(row: "related", items: t.related.map(\.id)), .init(row: "relatedAnime", items: relatedAnime.map(\.id))]
            + AwardsSection.lines(t.animeAwards, [], anime: true) + AwardsSection.lines(t.awards, t.places)
            + [.init(row: "facts", items: InformationSection.items(facts?.lines ?? []))]
    }

    /// Left and right step along a row; among the episodes, to the season before or after.
    private func side(_ by: Int) -> KeyPress.Result {
        if nav.focus?.row == "episodes" {
            if let i = title.seasons.firstIndex(of: title.season), title.seasons.indices.contains(i + by) { pick(title.seasons[i + by], first: true) }
        } else { nav.move(dx: by, dy: 0) }
        return .handled
    }

    private func pick(_ season: Int, first: Bool = false) {
        withAnimation(Motion.quick) { title.season = season; desk.arc = nil }
        if first, let e = desk.listed(title).first { nav.set(CardID(row: "episodes", item: e.id)) }
    }

    // MARK: Hero

    static let backdropWidth: CGFloat = 1600

    private func hero(_ proxy: ScrollViewProxy) -> some View {
        let height = max(CGFloat(600).fitted, viewport.height * 0.78).rounded()
        let t = title.ref
        return ZStack(alignment: .bottomLeading) {
            ZStack {
                RemoteImage(t.poster, width: 200, height: 300)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: height)
                    .blur(radius: 48).opacity(0.6).clipped()
                RemoteImage(heroArt(desk.picture ?? t.backdrop, full: model.flag("heroFullQuality")), width: Self.backdropWidth, height: height)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: height).clipped()
                    .id(desk.picture ?? "").transition(.opacity)
                    .task(id: active && !trailer.showing && !reduceMotion ? desk.backdrops : []) { if active, !trailer.showing, !reduceMotion { await desk.turn() } }
                BackdropReel(trailer: trailer).frame(height: height)
                LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas, location: 0.03),
                                       .init(color: Theme.canvas.opacity(0.55), location: 0.45), .init(color: .clear, location: 1)],
                               startPoint: .bottom, endPoint: .top)
            }
            .frame(height: height)
            .clipped()
            .backgroundExtensionEffect()
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.85), location: 0), .init(color: Theme.canvas.opacity(0.35), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                if let line = title.extras?.tagline {
                    Text(line).font(.system(size: 13, weight: .medium)).textCase(.uppercase).tracking(2.6).foregroundStyle(Theme.inkSubtle)
                        .lineLimit(2).frame(maxWidth: 720, alignment: .leading).padding(.bottom, 16).transition(.opacity)
                }
                TitlePlate(title: t)
                facts.frame(maxWidth: .infinity, alignment: .leading).padding(.top, CGFloat(24).fitted)
                    .overlay(alignment: .bottomTrailing) {
                        if viewport.width >= 860, let first = corner.first {
                            AwardsCorner(awards: corner, anime: first.prize.isAnime, id: CardID(row: "top", item: "awards"), nav: nav) {
                                withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { proxy.scrollTo(AwardsSection.top(anime: first.prize.isAnime), anchor: UnitPoint(x: 0, y: 0.15)) }
                            }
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
        .onGeometryChange(for: Double.self) { g in
            heroShare(g)
        } action: { visible = $0 }
        .runsTrailer(trailer, .title, model: model, title: t, meta: title.meta,
                     wanted: model.settings?["detailTrailerAutoplay"]?.bool == true && active && !model.playerCovers && model.trailer == nil, visible: visible)
        .modifier(ScrollUpTrailer(on: model.settings?["scrollUpTrailer"]?.bool == true && active && !trailers.isEmpty && !model.playerCovers && model.trailer == nil,
                                  atTop: visible >= 1, open: watchTrailer))
        .id("top")
    }

    /// An anime's own prizes come before the others.
    private var corner: [TitleAward] { title.animeAwards.isEmpty ? TitleAward.forCorner(title.awards) : title.animeAwards }

    private var facts: some View {
        let m = title.meta
        let year = m?.releaseInfo ?? title.ref.releaseInfo
        let parts: [String] = [year, (m?.genres ?? title.ref.genres).prefix(3).map(GenreNames.shown).joined(separator: ", "), m?.runtime]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return FlowLine(spacing: 12) {
            if let r = title.extras?.rating {
                Text(r).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).frame(height: 19).background(Theme.fill, in: .rect(cornerRadius: 5)).transition(.opacity)
            }
            ForEach(parts, id: \.self) { Text($0) }
            if !kid { ForEach(scores, id: \.name) { s in Text("\(s.name) \(s.value)").foregroundStyle(Theme.ink.opacity(0.86)).transition(.opacity) } }
            ForEach(title.accolades) { a in AccoladePill(accolade: a, nav: nav) { model.open(.curated(a.list), from: nil) }.transition(.opacity) }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Theme.inkMuted)
        .lineLimit(1)
        .id("accolades")
    }

    private var today: String { session?.browsing.clock.today ?? "" }
    private var ahead: [ReleaseDates.Release]? { title.extras?.dates?.ahead(today: today) }
    private var upcoming: Bool {
        guard title.meta != nil else { return false }
        return title.extras?.dates?.isUpcoming(today: today) ?? ReleaseDates.isUpcoming(year: title.meta?.releaseInfo ?? title.ref.releaseInfo, today: today)
    }
    private var hasMore: Bool { session != nil && !kid && title.meta != nil }

    /// The two scores the Mac's title page shows (detail.tsx MAC_TITLE_SCORES).
    private var scores: [(name: String, value: String)] {
        let id = title.meta?.id ?? title.ref.id, r = title.ratings
        let head = headScores(id: id, listed: title.meta?.imdbRating ?? (id.hasPrefix("tt") && title.ref.id.hasPrefix("tt") ? title.ref.imdbRating : nil), anime: nil, omdbImdb: r?.imdb, rt: r?.rtCritics)
        var out: [(String, String)] = []
        if let v = head.imdb { out.append(("IMDb", v)) }
        if let v = head.rt { out.append(("Rotten Tomatoes", "\(v)%")) }
        return out
    }

    /// With words on one line, else pictures alone but for Play, else on as many lines as it takes.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CGFloat(12).fitted) { buttons }
            HStack(spacing: CGFloat(10).fitted) { buttons }.environment(\.compactActions, true)
            FlowLine(spacing: CGFloat(10).fitted) { buttons }.environment(\.compactActions, true)
        }
        .animation(Motion.quick, value: title.meta != nil)
        .animation(Motion.quick, value: title.failed)
        .animation(Motion.quick, value: trailers.isEmpty)
        .animation(Motion.quick, value: upcoming)
    }

    @ViewBuilder private var buttons: some View {
        if upcoming {
            ArtAction(id: Self.play, nav: nav, title: ([tr("Upcoming")] + [ReleaseWords.soon(title.extras?.dates?.date, today: today)].compactMap { $0 }).joined(separator: " · "), symbol: "calendar.badge.clock") { playMain() }
                .help(tr("Not officially released yet. Click to search anyway in case of an early release."))
                .transition(.opacity)
        } else {
            ArtAction(id: Self.play, nav: nav, primary: true, title: playLabel, symbol: "play.fill") { playMain() }.modifier(PlayModeTip(model: model))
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
                .contentTransition(.opacity)
                .animation(Motion.quick, value: saved)
                .contextMenu { CollectionsMenu(model: model, session: session, title: title.ref) }
                .transition(.opacity)
        }
        if !trailers.isEmpty {
            ArtAction(id: CardID(row: "top", item: "trailer"), nav: nav, title: tr("Trailer"), symbol: "movieclapper", action: watchTrailer)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { trailerPlace = $0 }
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

    private func watchTrailer() { model.showTrailer(TrailerRequest(title: title.ref, ids: trailers, origin: trailerPlace)) }

    private var playLabel: String {
        if model.extras.party.shared { return tr("Play Together") }
        if title.ref.isMovie {
            return title.resumeMs(title.ref.id) != nil ? tr("Resume") : tr("Play")
        }
        guard let o = title.opening else { return tr("Play") }
        let s = o.episode.season, e = o.episode.episode
        return o.resume && title.resumes ? tr("Resume S{s}:E{e}", ["s": s, "e": e]) : tr("Play S{s}:E{e}", ["s": s, "e": e])
    }

    /// The list has a button of its own where Play doesn't open it.
    private var picksSources: Bool { model.flag("instantPlay") }
    private var marksFilm: Bool { !kid && title.ref.isMovie && title.meta != nil && model.flag("showWatchedButton") }

    private func playMain(list: Bool = false) {
        if title.ref.isMovie {
            start(SourcesRequest(title: title.ref, videoId: title.meta?.id ?? title.ref.id, startMs: title.resumeMs(title.ref.id)), list: list)
        } else if let o = title.opening {
            play(o.episode, list: list)
        } else if let m = title.meta {
            // Not out yet, and no episode listed: its first one, should it be early.
            if let first = m.videos.first { play(first, list: list) } else { start(SourcesRequest(title: title.ref, videoId: "\(m.id):1:1"), list: list) }
        }
    }

    private func play(_ v: Video, list: Bool = false) {
        start(SourcesRequest(title: title.ref, videoId: v.id, episode: v, startMs: title.resumeMs(v.id)), list: list)
    }

    private func start(_ r: SourcesRequest, list: Bool) {
        if list { model.showSources(r) } else { model.launch(r) }
    }

    // MARK: Body

    private var bodyContent: some View {
        let sizes = CardSizes(width: max(viewport.width, 400), windowWidth: windowWidth)
        return VStack(alignment: .leading, spacing: 44) {
            story
            if !title.ref.isMovie, title.meta != nil, !title.seasons.isEmpty {
                episodesSection.padding(.horizontal, Theme.pageInset)
            }
            if let next = title.anime?.next { AiringBanner(next: next).transition(.opacity) }
            if let c = title.extras?.facts?.credits, !c.isEmpty { CrewSection(model: model, credits: c, nav: nav).transition(.opacity) }
            cast(sizes)
            if let c = title.anime?.characters, !c.isEmpty { CharacterRow(characters: c, sizes: sizes, nav: nav).transition(.opacity) }
            if seriesFilms.count > 1, let s = title.series {
                TitleRow(model: model, session: session, nav: nav, row: "series", title: s.name, items: seriesFilms, sizes: sizes,
                         all: kid ? nil : { model.open(.saga(Saga(id: s.id, name: s.name, backdrop: s.backdrop, count: s.parts.count)), from: nil) })
                    .transition(.opacity)
            }
            if !title.related.isEmpty {
                TitleRow(model: model, session: session, nav: nav, row: "related", title: kid ? tr("More to explore") : tr("More like this"), items: title.related, sizes: sizes).transition(.opacity)
            }
            if !relatedAnime.isEmpty {
                TitleRow(model: model, session: session, nav: nav, row: "relatedAnime", title: tr("Related Anime"), items: relatedAnime, sizes: sizes, captions: relations).transition(.opacity)
            }
            if !title.animeAwards.isEmpty {
                AwardsSection(model: model, title: tr("Anime Awards & Recognition"), awards: title.animeAwards, anime: true, wide: viewport.width >= 1040, nav: nav).transition(.opacity)
            }
            if !title.awards.isEmpty || !title.places.isEmpty {
                AwardsSection(model: model, title: tr("Awards & Recognition"), awards: title.awards, places: title.places, wide: viewport.width >= 1040, nav: nav).transition(.opacity)
            }
            if let names = title.anime?.names(besides: title.ref.name), !names.isEmpty { NamesSection(names: names).transition(.opacity) }
            if let f = title.extras?.facts, !f.lines.isEmpty { InformationSection(model: model, facts: f, nav: nav).transition(.opacity) }
            if let w = title.anime?.watching, !w.isEmpty { WatchingSection(shares: w).transition(.opacity) }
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
        let words = title.meta?.description ?? title.ref.description ?? "", wide = viewport.width >= 1040 && !words.isEmpty
        if !words.isEmpty || !title.services.isEmpty {
            (wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 56)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))) {
                if !words.isEmpty {
                    Text(words)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.ink.opacity(0.86))
                        .lineSpacing(3)
                        .frame(maxWidth: 720, alignment: .leading)
                }
                if !title.services.isEmpty { WatchOnRow(services: title.services, nav: nav).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity) }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private var relatedAnime: [TitleRef] { (title.anime?.related ?? []).map { TitleRef($0.meta) } }
    /// "Sequel · Movie · 2020"
    private var relations: [String: String] {
        Dictionary((title.anime?.related ?? []).map { r in (r.id, [Words.current.text(r.relation), r.format.map { Words.current.text($0) }, r.meta.releaseInfo].compactMap { $0 }.joined(separator: " · ")) }) { a, _ in a }
    }

    private var seriesFilms: [TitleRef] { title.series?.parts.map(TitleRef.init) ?? [] }

    /// Who is in it. Without TMDB they are names alone, and lead nowhere.
    @ViewBuilder private func cast(_ sizes: CardSizes) -> some View {
        if let first = title.people.first {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Cast"))
                if first.number == 0 {
                    Text(title.people.map(\.name).joined(separator: " · ")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
                } else {
                    Strip(row: "cast", items: title.people, nav: nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo, aspect: 1, round: true) })
                    } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit) }
                }
            }
            .id("cast")
            .transition(.opacity)
        }
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(tr("Episodes")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Menu {
                    ForEach(title.seasons, id: \.self) { s in
                        Button(seasonName(s)) { pick(s) }
                    }
                    if !desk.arcs.isEmpty {
                        Section(tr("Arcs")) { ForEach(desk.arcs) { a in Button(a.name) { withAnimation(Motion.quick) { desk.arc = a.id } } } }
                    }
                } label: {
                    Text(desk.arcs.first { $0.id == desk.arc }?.name ?? seasonName(title.season))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .tint(Theme.ink)
                .fixedSize()
            }
            let listed = desk.listed(title)
            HStack(spacing: 14) {
                Text(tr("{n} episodes", ["n": listed.count])).foregroundStyle(Theme.inkSubtle)
                if !desk.hidden.isEmpty {
                    Button(desk.showsHidden ? tr("Hide hidden episodes") : tr("Show hidden episodes")) { withAnimation(Motion.quick) { desk.showsHidden.toggle() } }
                        .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).transition(.opacity)
                }
            }
            .font(Typeface.small)
            .padding(.bottom, 8)
            LazyVStack(alignment: .leading, spacing: 0) {
                let next = listed.first { !title.watched.contains($0.key) }?.id
                ForEach(listed, id: \.id) { v in episodeRow(v, next: v.id == next).transition(.opacity) }
            }
            .id(desk.arc ?? "\(title.season)")
            .task(id: title.season) { await desk.score(title, model, season: title.season) }
            .transition(.opacity)
            .padding(.horizontal, -16) // the rows' own inset, so the stills line up with the heading
        }
    }

    private func seasonName(_ s: Int) -> String { s == 0 ? tr("Specials") : tr("Season {n}", ["n": s]) }

    private func episodeRow(_ v: Video, next: Bool) -> some View {
        let id = CardID(row: "episodes", item: v.id), lit = nav.lit(id).on
        let seen = title.watched.contains(v.key)
        // Shown while the pointer or the keyboard is on it.
        let mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        let partWay = title.place?.state?.videoId == v.id ? title.place?.progress : nil
        let _ = nav.pressing(id) { play(v) }
        // Small enough beside the words in a narrow window, whatever size is asked for.
        let w = (200 * min(max(model.setting("episodeCardScale")?.looseDouble ?? 1, 1), 1.45) * Double(PageFit.shared.scale)).rounded(), still = CGSize(width: w, height: (w * 0.56).rounded())
        let veiled = desk.hidden.contains(v.key)
        return Button { play(v) } label: {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .bottomLeading) {
                        RemoteImage(episodeStill(v.thumbnail, sharp: model.flag("hdEpisodeImages")) ?? title.ref.backdrop, width: still.width, height: still.height)
                            .frame(width: still.width, height: still.height)
                            .hidden(mask.still, radius: 14)
                            .background(Theme.elevated)
                        if let p = partWay, p > 0, !seen {
                            Rectangle().fill(Theme.accent).frame(width: still.width * CGFloat(p), height: 3)
                        }
                        Text("\(v.episode)")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 6).frame(height: 20)
                            .background(.black.opacity(0.5), in: .rect(cornerRadius: 6))
                            .padding(8)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .frame(width: still.width, height: still.height)
                    .clipShape(.rect(cornerRadius: 10))
                    .lift(lit, width: still.width)
                    if seen {
                        Label(tr("Watched"), systemImage: "checkmark")
                            .font(Typeface.small)
                            .foregroundStyle(Theme.inkMuted)
                            .labelStyle(.titleAndIcon)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(v.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        .hidden(mask.title, radius: 5)
                    Text(meta(v)).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    if let o = v.overview, !o.isEmpty, model.flag("showEpisodeDescription") {
                        Text(o).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineLimit(2).padding(.top, 2)
                            .hidden(mask.words, radius: 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DownloadButton(model: model, title: title.ref, videoId: v.id, video: v, shown: lit)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
            .opacity(veiled ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .id(id.key)
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contextMenu {
            if picksSources { Button(tr("Sources")) { play(v, list: true) } }
            if let m = title.meta, !kid {
                Button(seen ? tr("Mark as unwatched") : tr("Mark watched")) {
                    Task {
                        if await model.setWatched(m, video: v, on: !seen) {
                            withAnimation(Motion.quick) { if seen { title.watched.remove(v.key) } else { title.watched.insert(v.key) } }
                        }
                    }
                }
                if model.flag("episodeHiding") {
                    Button(veiled ? tr("Show episode") : tr("Hide episode"), systemImage: veiled ? "eye" : "eye.slash") { desk.hide(v, of: title, !veiled) }
                }
            }
        }
    }

    private func meta(_ v: Video) -> String {
        var parts = [tr("S{s} E{e}", ["s": v.season, "e": v.episode])]
        if let r = v.released, let ms = Optional(isoMs(r)), ms > 0 {
            parts.append(Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language))))
        }
        if let s = desk.scores[v.season], let n = s.scores[v.episode] { parts.append(CardScore(s.imdb ? .imdb : .tmdb, n).caption) }
        return parts.joined(separator: " · ")
    }

    private func toggleFilm(_ m: Meta) {
        Task {
            let on = !title.filmWatched
            if await model.setWatched(m, video: nil, on: on) { withAnimation(Motion.quick) { title.filmWatched = on } }
        }
    }
}

/// The way back, in the same place on every page: on the page's own left margin.
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .padding(.leading, Theme.pageInset)
        .padding(.top, 52)
        .help(tr("common.back"))
        .keyboardShortcut("[", modifiers: .command)
    }
}
