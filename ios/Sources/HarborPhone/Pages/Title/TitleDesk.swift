import HarborKit
import SwiftUI

/// What a title's page has of its title for as long as it is open. Loading goes on while another page lies over it.
@MainActor @Observable
final class TitleDesk {
    let title: TitleModel
    let episodes = EpisodesModel()
    let out = OutSoFar()
    /// The trailers on YouTube, best first; nil until it is known whether there are any.
    private(set) var trailers: [String]?
    /// The Trailer button was pressed before that was known, and shows that it is at work.
    private(set) var seeksTrailer = false
    /// Where that button is.
    @ObservationIgnored weak var trailerFrom: UIView?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var finding: Task<[String]?, Never>?
    @ObservationIgnored private let finds: (@MainActor (TitleModel) async -> [String]?)?

    /// `finds`: stands for asking the addons and TMDB for its trailers; nil where they can't be asked.
    init(_ ref: TitleRef, finds: (@MainActor (TitleModel) async -> [String]?)? = nil) { title = TitleModel(ref: ref); self.finds = finds }

    func open(_ app: AppModel) {
        guard work == nil else { return again(app) }
        work = Task {
            await title.load(app)
            guard title.meta != nil else { return }
            episodes.hidesSome = app.flag("episodeHiding")
            Task { await episodes.load(title, app) }
        }
        Task { _ = await trailerIds(app) }
    }

    /// Asked for with the page's first frame and not once all else of it is there: finding them takes a question or two.
    /// Nil where nobody could be asked: there may be some, and the next one to want them asks again.
    func trailerIds(_ app: AppModel) async -> [String]? {
        if let trailers { return trailers }
        let task = finding ?? Task { [title, finds] in
            if let finds { return await finds(title) }
            let sources = app.browse?.sources(app.addons)
            return await TrailerFinder(app: app).ask(title.ref, meta: try? await app.meta(title.ref), addonFirst: sources?.strict == true && sources?.tmdbLeads(.trailers) == false)
        }
        finding = task
        let found = await task.value
        if finding == task { finding = nil }
        if trailers == nil, let found { withAnimation(Motion.quick) { trailers = found } }
        return found
    }

    /// The Trailer button: the trailers, as soon as they are known. Empty where there are none, or where it was pressed twice; nil where they couldn't be asked for.
    func pressTrailer(_ app: AppModel) async -> [String]? {
        if let trailers { return trailers }
        guard !seeksTrailer else { return [] }
        withAnimation(Motion.quick) { seeksTrailer = true }
        let found = await trailerIds(app)
        withAnimation(Motion.quick) { seeksTrailer = false }
        return found
    }

    /// After it couldn't be loaded.
    func retry(_ app: AppModel) {
        withAnimation(Motion.quick) { title.failed = false; trailers = nil }
        work = nil; finding = nil
        open(app)
    }

    /// The page is come back to: something was watched, or changed elsewhere.
    func again(_ app: AppModel) {
        guard title.meta != nil else { if title.failed { retry(app) }; return }
        Task {
            await app.progressSaved()
            await title.refresh(app)
            await title.readElsewhere(app)
            await title.track(app)
            await title.readLists(app)
        }
    }

    /// Many pages may be open: only the one in sight looks again at once, the others as they are come back to (`open`).
    func filmOver(_ app: AppModel, seen: Bool) { if seen { again(app) } }

    func act(_ app: AppModel) -> MainAct {
        let today = app.browse?.browsing.clock.today ?? ""
        return MainAct(film: title.ref.isMovie, episode: title.opening?.episode, begun: title.begun,
                       upcoming: title.isUpcoming(today: today), soon: ReleaseWords.soon(title.extras?.dates?.date ?? title.meta?.released.map { String($0.prefix(10)) }, today: today))
    }

    /// `list`: to pick from, whatever the settings say of Play.
    func play(_ app: AppModel, list: Bool = false) {
        guard let r = title.main else { return }
        if list || act(app).asks { app.showSources(r) } else { app.launch(r) }
    }

    func play(_ v: Video, _ app: AppModel, list: Bool = false) {
        if list { app.showSources(title.request(v)) } else { app.launch(title.request(v)) }
    }

    /// An episode was pressed, in whichever list. One that isn't out has nothing to play: its own page says when it comes.
    func press(_ v: Video, _ app: AppModel, from card: String? = nil) {
        if let b = app.browse, !b.isKid, EpisodeDates.isUpcoming(v.released, b.browsing.clock), let p = page(of: v) { Way.shared.open(p, from: card) } else { play(v, app) }
    }

    /// The name of an episode's card in the season's row, for its page to grow out of.
    func card(of v: Video) -> String { "episode \(title.ref.id)|\(v.id)" }

    /// An episode's own page.
    func page(of v: Video) -> Page? { title.meta.map { .episode(EpisodeRef(title: title.ref, video: v, meta: $0, show: episodes.show)) } }

    /// The facts under the name; from the card alone until the details are there.
    func facts(kid: Bool) -> String {
        let t = title.ref, m = title.meta, seasons = title.seasons.count { $0 > 0 }
        let length = t.isMovie ? (m?.runtime ?? t.runtime).map(Self.minutes) : seasons > 1 ? tr("{n} seasons", ["n": seasons]) : nil
        return TitleLine.words(kind: t.isMovie ? tr("Movie") : tr("TV show"), genres: (m?.genres ?? t.genres).map(GenreNames.shown), year: m?.releaseInfo ?? t.releaseInfo,
                               length: length, rated: title.extras?.rating, seen: t.isMovie && title.filmWatched ? tr("Watched") : nil)
    }

    /// "148 min" in the app's language; whatever else an addon wrote stays.
    static func minutes(_ said: String) -> String {
        guard let m = said.wholeMatch(of: /(\d+) ?min.*/) else { return said }
        return tr("{n} min", ["n": String(m.1)])
    }
}

/// Which episodes are out up to each one. Every card's menu asks, so a show is gone through once and not once a card.
@MainActor
final class OutSoFar {
    private var videos: [Video] = [], hour = -1
    private var shown: [SeasonEpisode] = [], specials: [SeasonEpisode] = []
    /// How often a show was gone through.
    private(set) var readings = 0

    func upTo(_ v: Video, in all: [Video], now: Int) -> ArraySlice<SeasonEpisode> {
        if all != videos || now / 3_600_000 != hour {
            videos = all; hour = now / 3_600_000; readings += 1
            func out(_ special: Bool) -> [SeasonEpisode] {
                all.filter { ($0.season == 0) == special }.max { ($0.season, $0.episode) < ($1.season, $1.episode) }.map { EpisodeRules.upTo($0, in: all, now: now) } ?? []
            }
            (shown, specials) = (out(false), out(true))
        }
        return (v.season == 0 ? specials : shown).prefix { ($0.season, $0.episode) <= (v.season, v.episode) }
    }
}
