import HarborKit
import Observation
import SwiftUI

/// What the panel beside the film lists: the show that plays or, of an anime whose seasons are titles of their own,
/// another of its parts (use-season-browser.ts, use-anime-entries.ts), with what is known of its episodes.
@MainActor
@Observable
final class EpisodeBrowser {
    private(set) var title: TitleRef
    private(set) var meta: Meta?
    var season = 1
    private(set) var parts: [AnimeParts.Part] = []
    /// The one of `parts` that is looked at.
    private(set) var part: String?
    private(set) var watched: Set<String> = []
    private var notes: [Int: [Int: EpisodeNote]] = [:]
    private var scores: [String: Double] = [:]
    /// Only its addon's words and count are wanted first.
    @ObservationIgnored private var own = false
    @ObservationIgnored private var asked: Set<String> = []
    /// The part that plays.
    @ObservationIgnored private var playing: String?
    @ObservationIgnored private unowned let model: PlayerModel

    init(_ model: PlayerModel) {
        self.model = model
        title = model.request.title
        home()
    }

    private func home() {
        if title.id != model.request.title.id { forget() }
        title = model.request.title
        meta = model.request.meta
        season = model.request.numbers?.season ?? seasons.first ?? 1
        playing = AnimeParts.entry(video: model.request.videoId, title: title.id)
        part = playing
    }

    private func forget() { watched = []; notes = [:]; scores = [:]; asked = [] }

    /// It lists the title that plays.
    var isHome: Bool { title.id == model.request.title.id }
    var videos: [Video] { meta?.videos ?? [] }
    var seasons: [Int] { Set(videos.map(\.season)).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }

    /// What plays is another episode now, maybe of another part.
    func follow() async {
        home()
        await read()
    }

    func load() async {
        async let own: Void = read()
        async let all: Void = findParts()
        _ = await (own, all)
    }

    private func findParts() async {
        guard let app = model.appModel, let id = playing, let m = model.request.meta, parts.isEmpty else { return }
        let found = await app.mind.parts.chain(of: id, m)
        guard found.count > 1 else { return }
        withAnimation(Motion.quick) { parts = found }
    }

    private func read() async {
        guard let app = model.appModel, let m = meta else { return }
        let id = title.id
        let seen = await app.watched(m, place: await app.place(of: title, imdb: m.imdbId)).episodes, all = await app.extras.lists.with(seen, m)
        guard id == title.id else { return }
        withAnimation(Motion.quick) { watched = all }
        await need()
    }

    /// The words and scores of the season that is looked at.
    func need() async {
        guard let app = model.appModel, let b = app.browse, !b.isKid, let m = meta else { return }
        let id = title.id, tt = m.imdbId ?? m.id, imdb = tt.hasPrefix("tt") ? String(tt.prefix { $0 != ":" }) : nil
        let wanted = Set(videos.filter { $0.season == season }.compactMap(\.place?.season)).filter { asked.insert("\(id)|\($0)").inserted }
        guard !wanted.isEmpty else { return }
        own = b.sources(app.addons).strict
        var show: String?
        if let key = b.tmdbKey { show = await b.tmdb.showId(key, m) }
        for n in wanted.sorted() {
            if let show {
                let got = await b.episodes.season(show, n)
                guard id == title.id else { return }
                if !got.isEmpty { withAnimation(Motion.quick) { notes[n] = got } }
            }
            guard app.flag("showEpisodeRating") else { continue }
            let got = await b.episodes.scores(imdb: imdb, season: n, omdbKey: b.omdbKey)
            guard id == title.id else { return }
            if !got.isEmpty { withAnimation(Motion.quick) { scores.merge(got) { $1 } } }
        }
    }

    var items: [EpisodeItem] {
        videos.filter { $0.season == season }.sorted { $0.episode < $1.episode }.map { v in
            let at = v.place, note = at.flatMap { notes[$0.season]?[$0.episode] }, score = at.flatMap { scores[$0.key] }
            return EpisodeItem(video: v.noted(note, own: own), runtime: note?.runtime, score: score ?? note?.vote, imdb: score != nil)
        }
    }

    // MARK: Seasons and parts

    static func name(_ n: Int) -> String { n == 0 ? tr("Specials") : tr("Season {n}", ["n": n]) }
    func name(_ p: AnimeParts.Part) -> String { p.season.map(Self.name) ?? p.meta.name }

    /// What the menu says is looked at.
    var heading: String { season != 0 && parts.count > 1 ? parts.first { $0.id == part }.map(name) ?? Self.name(season) : Self.name(season) }

    func show(season n: Int) {
        withAnimation(Motion.quick) { season = n }
        Task { await need() }
    }

    func show(part p: AnimeParts.Part) {
        guard p.id != part || season == 0 else { return }
        withAnimation(Motion.quick) {
            if p.id == playing { home() } else {
                forget()
                part = p.id
                title = TitleRef(p.meta)
                meta = p.meta
                season = seasons.first ?? 1
            }
        }
        Task { await read() }
    }

    struct Jump { var label: String; var go: () -> Void }

    /// To the season before or after, or else to the part.
    func jump(_ by: Int) -> Jump? {
        let all = seasons.filter { $0 != 0 }
        if let i = all.firstIndex(of: season), all.indices.contains(i + by) {
            let n = all[i + by]
            return Jump(label: Self.name(n)) { [weak self] in self?.show(season: n) }
        }
        guard parts.count > 1, let i = parts.firstIndex(where: { $0.id == part }), parts.indices.contains(i + by) else { return nil }
        let p = parts[i + by]
        return Jump(label: name(p)) { [weak self] in self?.show(part: p) }
    }
}
