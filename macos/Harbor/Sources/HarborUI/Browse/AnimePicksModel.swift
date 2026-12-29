import HarborKit
import Observation
import SwiftUI

/// "Top Picks for You" on Anime: others on each visit. What the next visit shows is made during this
/// one, so the row stands at once and doesn't change under who is looking at it.
@MainActor
@Observable
final class AnimePicksModel {
    static let row = "topPicks"
    private struct Kept: Codable {
        var now: [TitleRef] = [], next: [TitleRef] = []
        var shown = ShownPicks()
        /// What `next` was made for, and when.
        var tuning = "", made = 0
    }
    private(set) var items: [TitleRef] = []
    /// Weak, and kept for the length of a load: a page may outlast its session (see PeopleModel).
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private let profile: String
    @ObservationIgnored private let store = FileStore("anime-picks")
    @ObservationIgnored private var kept = Kept()
    @ObservationIgnored private var task: (mark: String, run: Task<Void, Never>)?

    init(_ session: BrowseSession) {
        self.session = session
        profile = session.profile.syncId
        kept = store.string(profile).flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) } ?? Kept()
        items = (kept.next.isEmpty ? kept.now : kept.next).filter { !session.isWatched($0) }
    }

    /// The page was opened, or tuned. Asked for once the page's own rows are there: MyAnimeList answers one question at a time.
    func load(_ model: AppModel, hero: [TitleRef]) {
        let tuning = AnimeTuning(model.settings), mark = "\(tuning.genres.prefix(3))|\(tuning.hiddenOrigins.sorted())|\(tuning.hideWatched)"
        guard let session, !session.isKid, task?.mark != mark else { return }
        let watching = model.continueWatching(.anime).map(\.title), taken = Set((hero + watching).map(\.id))
        let ready = kept.tuning == mark && nowMs() - kept.made < 86_400_000 ? kept.next.filter { !session.isWatched($0) && !taken.contains($0.id) } : []
        if !ready.isEmpty { show(ready) }
        let finished = session.library.history.filter(\.watched).map { Meta(id: $0.item.id, type: $0.item.type, name: $0.item.name) }
        let seen = SeenTitles(ids: tuning.hideWatched ? session.watchedIds : [])
        task?.run.cancel()
        task = (mark, Task { [weak self, session] in
            var shows = ready.isEmpty
            while let self, !Task.isCancelled {
                let found = await session.browsing.animePicks(tuning, watching: watching.map(Meta.init), finished: finished, hero: hero.map(Meta.init), seen: seen, shown: kept.shown).map(TitleRef.init)
                guard !Task.isCancelled else { return }
                if shows, !found.isEmpty { withAnimation(Motion.quick) { self.show(found) }; shows = false; continue }
                (kept.next, kept.tuning, kept.made) = (found, mark, nowMs())
                save()
                task = nil
                return
            }
        })
    }

    private func show(_ picks: [TitleRef]) {
        items = picks
        (kept.now, kept.next) = (picks, [])
        kept.shown.show(picks.map(\.name))
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(kept) { store.set(String(decoding: d, as: UTF8.self), for: profile) }
    }
}

extension Meta {
    init(_ t: TitleRef) { self.init(id: t.id, type: t.type, name: t.name, poster: t.poster, background: t.background) }
}
