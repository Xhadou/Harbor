import HarborKit
import Observation
import SwiftUI

/// What a show's episode list has besides the episodes: their scores, the story's arcs, the ones
/// hidden; and the pictures a title's backdrop goes through.
@MainActor
@Observable
final class EpisodeDesk {
    private(set) var scores: [Int: SeasonScores] = [:]
    private(set) var arcs: [StoryArc] = []
    /// The arc listed in place of a season.
    var arc: String?
    private(set) var hidden: Set<String> = []
    var showsHidden = false
    private(set) var backdrops: [String] = []
    private(set) var backdrop = 0
    @ObservationIgnored private var asked: Set<Int> = []
    @ObservationIgnored private var tmdb: String?
    @ObservationIgnored private var store: HiddenEpisodes?

    func load(_ title: TitleModel, _ model: AppModel) async {
        guard let b = model.browse, !b.isKid else { return }
        if model.flag("episodeHiding"), let p = model.active {
            store = HiddenEpisodes(model.store, profile: p.syncId)
            hidden = store?.of(title.meta?.id ?? title.ref.id) ?? []
        }
        let id = title.ref.id
        tmdb = id.hasPrefix("tmdb:") ? id : b.ids.tmdb(id)
        if tmdb == nil, id.hasPrefix("tt"), b.hasKey { tmdb = try? await b.browsing.title(imdb: id, type: title.ref.type)?.meta.id }
        guard let tmdb, !Task.isCancelled else { return }
        if !title.ref.isMovie, model.flag("episodeArcGroups") {
            let found = await b.browsing.arcs(tmdb: tmdb)
            withAnimation(Motion.quick) { arcs = found }
        }
        if model.flag("heroBackdropCarousel") {
            var all = await b.browsing.backdrops(tmdb: tmdb)
            if let own = title.ref.backdrop, all.count > 1 { all.removeAll { $0.split(separator: "/").last == own.split(separator: "/").last }; all.insert(own, at: 0) }
            backdrops = all
        }
    }

    func score(_ title: TitleModel, _ model: AppModel, season: Int) async {
        guard model.flag("showEpisodeRating"), let b = model.browse, !b.isKid, asked.insert(season).inserted else { return }
        let imdb = title.meta?.imdbId ?? (title.ref.id.hasPrefix("tt") ? title.ref.id : nil)
        if tmdb == nil { tmdb = title.ref.id.hasPrefix("tmdb:") ? title.ref.id : b.ids.tmdb(title.ref.id) }
        let found = await b.browsing.episodeScores(imdb: imdb, tmdb: tmdb, season: season, omdbKey: b.omdbKey)
        if found.scores.isEmpty { asked.remove(season); return }
        withAnimation(Motion.quick) { scores[season] = found }
    }

    func hide(_ v: Video, of title: TitleModel, _ on: Bool) {
        store?.set(title.meta?.id ?? title.ref.id, v, hidden: on)
        withAnimation(Motion.pick(Motion.open, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { if on { hidden.insert(v.key) } else { hidden.remove(v.key) } }
    }

    /// The season's episodes or the arc's, without the hidden ones.
    func listed(_ title: TitleModel) -> [Video] {
        var list = title.episodes
        if let arc, let a = arcs.first(where: { $0.id == arc }) {
            let by = Dictionary((title.meta?.videos ?? []).map { ($0.key, $0) }) { a, _ in a }
            list = a.episodes.compactMap { by[$0] }
        }
        return showsHidden || hidden.isEmpty ? list : list.filter { !hidden.contains($0.key) }
    }

    /// The next picture every so often (detail.tsx), while the page is looked at.
    func turn() async {
        while backdrops.count > 1, (try? await Task.sleep(for: .seconds(9))) != nil {
            let next = (backdrop + 1) % backdrops.count
            _ = await ImageCache.shared.image(backdrops[next], pixels: ImageCache.bucket(TitleView.backdropWidth * 2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.2)) { backdrop = next }
        }
    }

    var picture: String? { backdrops.indices.contains(backdrop) && backdrops.count > 1 ? backdrops[backdrop] : nil }
}
