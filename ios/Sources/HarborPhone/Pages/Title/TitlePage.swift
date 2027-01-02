import HarborKit
import SwiftUI

/// What lies over a title's page.
enum TitleSheet: Identifiable {
    case episodes, details, comments, threads, letterboxd, reviews(ReviewsModel, String)
    var id: String {
        switch self {
        case .episodes: "episodes"
        case .details: "details"
        case .comments: "comments"
        case .threads: "threads"
        case .letterboxd: "letterboxd"
        case .reviews: "reviews"
        }
    }
}

/// A film's or show's page: its picture, name and Play first, then what it is about, its episodes, who is in it, and what is like it.
struct TitlePage: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @Environment(\.dynamicTypeSize) private var type
    @State private var desk: TitleDesk?
    @State private var sheet: TitleSheet?
    @State private var place = UUID()
    /// Its picture is on screen, and not gone past.
    @State private var seen = true
    /// The page is the one in sight, not under another or in another tab.
    @State private var here = false

    private var spot: TrailerStage.Spot { .init(place: place, title: title.id) }
    private var kid: Bool { app.active?.kid == true }
    /// The names and pictures as far as they are known: the card's own at first, so the page has them from its first frame.
    private var ref: TitleRef { desk?.title.ref ?? title }
    private var tall: CGFloat { failed ? 320 : art == nil && desk?.title.meta != nil ? 440 : min(600, width * 1.32) }
    private var art: String? { desk?.title.seasonEntry?.meta.background ?? ref.backdrop }
    private var failed: Bool { desk?.title.failed == true && desk?.title.meta == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.rows) {
                VStack(spacing: 20) {
                    hero
                    if failed { EmptyView() } else if let desk { TitleButtons(desk: desk) } else { TitleButtons.room }
                }
                if let desk {
                    if failed { retry(desk) } else { TitleBody(desk: desk, sheet: $sheet) }
                } else { StoryWaiting() }
            }
            .padding(.bottom, 40)
            .animation(Motion.quick, value: desk?.title.meta == nil).animation(Motion.quick, value: failed)
        }
        .artPage(ref.name, until: tall - 210)
        .toolbar {
            if let desk, !kid, !failed { ToolbarItemGroup(placement: .topBarTrailing) { TitleShare(desk: desk); TitleMore(desk: desk) } }
        }
        .sheet(item: $sheet) { s in if let desk { TitleSheetPage(sheet: s, desk: desk).environment(app).says(app) } }
        .onAppear {
            if desk == nil { desk = TitleDesk(title) }
            desk?.open(app)
        }
        .onChange(of: app.playback == nil) { _, closed in if closed { desk?.filmOver(app, seen: here) } }
        .onReceive(NotificationCenter.default.publisher(for: System.becameActive)) { _ in Task { await desk?.title.wake(app) } }
        .onChange(of: [app.extras.sites.letterboxdOn, app.extras.sites.publicMetaState.connected]) { Task { await desk?.title.trackSites(app) } }
        .task(id: desk?.title.extras?.makeup) { if let t = desk?.title, let m = t.extras?.makeup { await app.extras.taste.reads(t.ref, as: t.asked, m) } }
        .task(id: desk?.title.main?.videoId) {
            // A page merely passed through asks for nothing.
            guard let r = desk?.title.main, desk?.title.meta != nil, (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            app.lookAhead(r)
        }
        .modifier(AnimeSeasons(desk: desk))
    }

    private var hero: some View {
        Banner(url: art, before: Portraits.shared.wide(title, app.browse), height: tall, trailer: spot) {
            VStack(spacing: 14) {
                let long = ref.logoArt == nil && ref.name.count > 40
                TitleMark(ref, width: long ? 290 : 270, height: 100, font: long ? .title2.bold() : .largeTitle.bold())
                Text(desk?.facts(kid: kid) ?? TitleLine.words(kind: title.isMovie ? tr("Movie") : tr("TV show"), genres: title.genres.map(GenreNames.shown), year: title.releaseInfo, length: nil, rated: nil, seen: nil))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).multilineTextAlignment(.center).lineLimit(type.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.75).contentTransition(.opacity)
                    // Any larger, the name would be pushed under the bar.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    // Over the end of the line, which may be as wide as the page.
                    .frame(maxWidth: .infinity).overlay(alignment: .topTrailing) { TrailerSign(spot: spot).offset(x: 14, y: -38) }
                if !failed { main }
            }
            .padding(.horizontal, Theme.inset).frame(maxWidth: 520)
        }
        .onSeen(share: 0.45) { seen = $0 }.onAppear { here = true }.onDisappear { here = false }
        .playsTrailer(title, in: spot, after: .milliseconds(1500), rests: here && seen && sheet == nil && !failed) { await desk?.trailerIds(app) ?? [] }
    }

    private var main: some View {
        let act = desk?.act(app) ?? MainAct(film: true, episode: nil, begun: false)
        // Which episode it is isn't known before the details are there.
        let waits = desk?.title.meta == nil && !title.isMovie
        return MainButton(act.words, symbol: act.symbol, busy: waits) { desk?.play(app) }
            .contextMenu { Button(tr("Sources"), systemImage: "list.bullet") { desk?.play(app, list: true) } }
            .animation(Motion.quick, value: act)
    }

    private func retry(_ desk: TitleDesk) -> some View {
        Nothing(symbol: "wifi.exclamationmark", title: tr("Couldn't load this title."), action: tr("Try again")) { desk.retry(app) }.padding(.top, 20)
    }
}

/// An anime's seasons are entries of their own: the page takes the picture and story of the one that is looked at.
struct AnimeSeasons: ViewModifier {
    let desk: TitleDesk?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .onChange(of: desk.flatMap { d in d.title.isAnime && !d.title.ref.isMovie ? d.episodes.began(d.title) : nil }) { _, day in desk?.title.look(at: day) }
            .onChange(of: desk?.title.isAnime) { _, anime in if anime == true, let desk { Task { await desk.episodes.turnedOutAnime(desk.title, app) } } }
            .task(id: desk?.title.anime != nil && desk?.episodes.ready == true) { if let desk { await desk.episodes.markFillers(desk.title) } }
    }
}

/// Everything under the buttons, in its order.
struct TitleBody: View {
    let desk: TitleDesk
    @Binding var sheet: TitleSheet?
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width

    private var title: TitleModel { desk.title }
    private var kid: Bool { app.active?.kid == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if title.meta == nil, title.story.isEmpty { StoryWaiting() } else if !title.story.isEmpty { StoryPart(words: title.story) }
            let scores = title.scores(kid: kid, settings: app.settings)
            if !scores.isEmpty { ScoreLine(scores: scores).transition(.opacity) }
        }
        if !title.ref.isMovie { EpisodesPart(desk: desk, sheet: $sheet) }
        CastPart(title: title)
        let films = title.seriesFilms, card = CardSize.poster(width)
        if !films.isEmpty, let s = title.series {
            Shelf(s.name, items: films, more: kid ? nil : { app.open(.saga(Saga(id: s.id, name: s.name, backdrop: s.backdrop, count: s.parts.count))) }) { PosterCard(title: $0, row: "series \(title.ref.id)", width: card) }.transition(.opacity)
        }
        if !title.related.isEmpty {
            Shelf(kid ? tr("More to explore") : tr("More like this"), items: title.related) { PosterCard(title: $0, row: "like \(title.ref.id)", width: card) }.transition(.opacity)
        }
        if let related = title.anime?.related, !related.isEmpty {
            Shelf(tr("Related Anime"), items: related) { r in
                VStack(alignment: .leading, spacing: 6) {
                    PosterCard(title: TitleRef(r.meta), row: "related \(title.ref.id)", width: card)
                    Text(TitleLine.joined([Words.current.text(r.relation), r.upcoming ? tr("Upcoming") : nil])).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).frame(width: card, alignment: .leading)
                }
            }
            .transition(.opacity)
        }
        DetailsPart(desk: desk, sheet: $sheet)
    }
}

/// The story, three lines of it until it is pressed.
struct StoryPart: View {
    let words: String
    @State private var whole = false
    @State private var cut = false

    var body: some View {
        Button { withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion)) { whole.toggle() } } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(words).font(.body).foregroundStyle(Theme.ink.opacity(0.86)).lineSpacing(2).multilineTextAlignment(.leading).lineLimit(whole ? nil : 3)
                    .background {
                        // Whether three lines are all of it.
                        ViewThatFits(in: .vertical) {
                            Text(words).font(.body).lineSpacing(2).hidden().onAppear { cut = false }
                            Color.clear.onAppear { cut = true }
                        }
                        .accessibilityHidden(true)
                    }
                if cut || whole { Text(whole ? tr("Show less") : tr("Show more")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkMuted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(cut || whole).padding(.horizontal, Theme.inset)
        .accessibilityLabel(words)
    }
}

private struct StoryWaiting: View {
    @State private var dim = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([1, 0.94, 0.6], id: \.self) { part in
                RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(height: 14).containerRelativeFrame(.horizontal, alignment: .leading) { w, _ in max(0, w - Theme.inset * 2) * part }
            }
        }
        .padding(.horizontal, Theme.inset).opacity(dim ? 0.5 : 1).animation(.easeInOut(duration: 0.9).repeatForever(), value: dim).onAppear { dim = true }.accessibilityHidden(true)
    }
}

/// "★ 8.7 IMDb  96% Rotten Tomatoes", always on one line.
struct ScoreLine: View {
    let scores: [TitleScore]

    var body: some View {
        HStack(spacing: 18) {
            ForEach(Array(scores.enumerated()), id: \.element.id) { i, s in
                HStack(spacing: 5) {
                    if i == 0 { Image(systemName: "star.fill").font(.footnote).foregroundStyle(Theme.ink) }
                    Text(s.text).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    Text(s.source.shown).foregroundStyle(Theme.inkMuted)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(s.source.shown) \(s.text)")
            }
        }
        .font(.subheadline).lineLimit(1).minimumScaleFactor(0.5).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Theme.inset).frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension TitleScore.Source {
    /// Whose it is; names that no language changes.
    @MainActor var shown: String {
        switch self {
        case .mal: "MyAnimeList"
        case .imdb: "IMDb"
        case .tmdb: "TMDB"
        case .rt: "Rotten Tomatoes"
        case .audience: tr("Rotten Tomatoes Audience")
        case .letterboxd: "Letterboxd"
        case .metacritic: "Metacritic"
        case .trakt: "Trakt"
        case .simkl: "Simkl"
        case .mdblist: "MDBList"
        }
    }
}
