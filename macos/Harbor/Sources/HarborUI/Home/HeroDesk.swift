import HarborKit
import SwiftUI

/// What the big picture says of its titles beyond what their lists did: the running time, the
/// scores, and where they stand today.
@MainActor
@Observable
final class HeroDesk {
    struct Facts: Hashable { var length: String?; var genres: [String] = []; var when: String?; var imdb: String?; var rt: TitleScore? }

    @ObservationIgnored private unowned let app: AppModel
    private(set) var facts: [String: Facts] = [:]
    private(set) var places: HeroPlaces?
    @ObservationIgnored private var asked: (day: Int, by: String)?

    init(app: AppModel) { self.app = app }

    /// A child sees no scores learnt for a grown-up, nor anybody another's places.
    func dropTheirs() { facts = [:]; places = nil; asked = nil }

    /// What Settings' choice fills it from, each title by the id addons know it by. Home doesn't wait long for it.
    func lists(_ feed: HeroFeed, _ b: BrowseSession) async -> [[TitleRef]] {
        let end = Date() + 4, trackers = app.trackers, outside = app.outside
        let asked = Task { await b.browsing.heroLists(feed, profile: b.profile.syncId, trackers: trackers, outside: outside) }
        let late = Task { try await Task.sleep(for: .seconds(4)); asked.cancel() }
        defer { late.cancel() }
        let found = await asked.value.map { l in
            Task {
                var out: [TitleRef] = []
                for m in l.prefix(8) { let t = TitleRef(m); out.append(Date() < end ? await b.resolved(t) : t) }
                return out
            }
        }
        var out: [[TitleRef]] = []
        for l in found { out.append(await l.value) }
        return out
    }

    func learn(_ t: TitleRef) async {
        let kid = app.active?.kid == true, id = t.id
        guard facts[id] == nil, let b = app.browse else { return }
        let m = try? await app.meta(t)
        var f = Facts(length: m?.runtime, genres: m?.genres ?? [], when: m?.releaseInfo)
        let imdb = String((m?.imdbId ?? id).prefix { $0 != ":" })
        // A child is shown no scores, as on a title's page.
        if !kid, imdb.hasPrefix("tt") {
            // Cinemeta's own number is IMDb's; OMDb's is newer, and has the critics'.
            f.imdb = id.hasPrefix("tt") ? m?.imdbRating.flatMap { (Double($0) ?? 0) > 0 ? $0 : nil } : nil
            if f.imdb == nil || b.omdbKey?.isEmpty == false {
                let found = await b.browsing.imdbScore(imdb, movie: t.isMovie, omdbKey: b.omdbKey)
                if let v = found.first(where: { $0.source == .imdb })?.value, v > 0 { f.imdb = String(format: "%.1f", v) }
                f.rt = found.first { $0.source == .rt }.map { TitleScore(.rt, "\(Int($0.value))%", number: $0.value) }
            }
        }
        guard !Task.isCancelled, app.browse === b, m != nil || f.imdb != nil else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { facts[id] = f }
    }

    /// Once a day for a profile, and never held up for.
    func rank() async {
        guard let p = app.active, !p.kid, let b = app.browse else { return }
        let day = nowMs() / 86_400_000
        guard asked?.day != day || asked?.by != p.syncId else { return }
        asked = (day, p.syncId)
        let found = await b.browsing.heroPlaces(profile: p.syncId, trackers: app.trackers, outside: app.outside)
        guard app.active?.syncId == p.syncId else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { places = found }
    }

    func places(_ t: TitleRef) -> [HeroPlace] {
        guard let places, let b = app.browse else { return [] }
        return places.of(Set([t.id, b.ids.tmdb(t.id), b.ids.imdb(t.id)].compactMap { $0 }), movie: t.isMovie)
    }
}
