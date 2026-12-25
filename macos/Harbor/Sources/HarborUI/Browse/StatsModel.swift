import HarborKit
import Observation
import SwiftUI

/// The profile's watching added up, and what its top titles have in common once they are looked up.
@MainActor
@Observable
final class StatsModel {
    private(set) var stats: WatchStats?
    private(set) var fromTrakt = false
    private(set) var ready = false
    private(set) var posters: [String: String] = [:]
    private(set) var genres: [WatchStats.Counted] = []
    private(set) var people: [WatchStats.Counted] = []

    func load(_ model: AppModel, _ session: BrowseSession) async {
        guard !ready else { return }
        if session.libraryState != .ready { await session.loadLibrary() }
        let names = Dictionary(session.library.saved.flatMap { e in e.ids.map { ($0, e.item.name) } }) { a, _ in a }
        let local = WatchEvent.local(history: session.library.history, marks: await model.vault.watchedTimes(session.profile.syncId), names: names)
        let (events, trakt) = await session.lists.lists.watchEvents(local: local)
        let sum = await Task.detached { WatchStats.of(events) }.value
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick) { stats = sum; fromTrakt = trakt; ready = true }
        let art = Dictionary((session.library.history + session.library.saved).compactMap { e in e.item.poster.map { (e.id, $0) } }) { a, _ in a }
        posters = art
        guard let top = sum?.top, !top.isEmpty else { return }
        var found: [String: Meta] = [:]
        await withTaskGroup(of: (String, Meta?).self) { group in
            for t in top { group.addTask { (t.id, try? await model.meta(TitleRef(t, poster: art[t.id]))) } }
            for await (id, m) in group { if let m { found[id] = m; if posters[id] == nil, let p = m.poster { withAnimation(Motion.quick) { posters[id] = p } } } }
        }
        guard !Task.isCancelled else { return }
        let faces = WatchStats.faces(top.compactMap { t in found[t.id].map { (t, $0) } })
        withAnimation(Motion.quick) { genres = faces.genres; people = faces.people }
    }
}

extension TitleRef {
    init(_ t: WatchStats.Title, poster: String?) { self.init(Meta(id: t.id, type: t.kind == .movie ? "movie" : "series", name: t.name, poster: poster)) }
}
