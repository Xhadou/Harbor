import HarborKit
import SwiftUI

/// Trakt's and Simkl's rows on Home (trakt/home-rails.ts, simkl/home-rails.ts). Home opens with the ones
/// it last had; they are asked for once it stands.
@MainActor
final class TrackerRows {
    private struct Kept: Codable, Equatable { var name: String; var rows: [ShelfRow] }

    private unowned let app: AppModel
    private let files = FileStore("lists")
    private var held: (profile: String, all: [String: Kept]) = ("", [:])
    /// What the rows were last made from, and when.
    private var made: (of: Int, at: ContinuousClock.Instant)?
    private lazy var today = SimklToday(app.trackers)

    init(app: AppModel) { self.app = app }

    private func kept(_ p: Profile) -> [String: Kept] {
        if held.profile != p.syncId {
            made = nil
            held = (p.syncId, files.string("rows.\(p.syncId)").flatMap { try? JSONDecoder().decode([String: Kept].self, from: Data($0.utf8)) } ?? [:])
        }
        return held.all
    }

    private func keep(_ p: Profile, _ t: Tracker, _ next: Kept?) {
        guard kept(p)[t.rawValue] != next else { return }
        held.all[t.rawValue] = next
        if let d = try? JSONEncoder().encode(held.all) { files.set(String(decoding: d, as: UTF8.self), for: "rows.\(p.syncId)") }
    }

    /// As last read, where the sign-in is still the one they came with.
    func shelves() async -> [ShelfRow] {
        guard let p = app.active, !p.kid else { return [] }
        let all = kept(p), simkl = SimklShelves(settings: app.settings)
        var out: [ShelfRow] = []
        for t in [Tracker.trakt, .simkl] where t == .trakt || simkl.on {
            guard let k = all[t.rawValue], let s = await app.trackers.session(p.syncId, t), k.name == s.username ?? "" else { continue }
            out += k.rows.filter { t == .trakt || simkl.shows($0.id) }
        }
        return out.map { var r = $0; r.title = tr(r.title); return r }
    }

    /// What each of the kept rows is called.
    func names(_ words: Words) -> [String: String] {
        guard let p = app.active, !p.kid else { return [:] }
        return Dictionary(kept(p).values.flatMap(\.rows).map { ($0.id, words.text($0.title)) }) { a, _ in a }
    }

    /// Asks again when half an hour has passed, or for another sign-in, key or choice.
    func refresh(byItself: Bool = false) async {
        guard let p = app.active, !p.kid, let b = app.browse else { return }
        let want = SimklShelves(settings: app.settings)
        let trakt = await app.trackers.session(p.syncId, .trakt), simkl = want.on ? await app.trackers.session(p.syncId, .simkl) : nil
        guard trakt != nil || simkl != nil else { return }
        _ = kept(p)
        let of = [AnyHashable(p.syncId), trakt?.username, simkl?.username, want, b.tmdbKey, b.lists.onTrakt.map(\.id)].hashValue
        if let made, made.of == of, .now - made.at < .seconds(1800) { return }
        made = (of, .now)
        func rows(_ found: [TrackerShelf]) -> [ShelfRow] {
            found.map { ShelfRow(id: $0.key, title: $0.name, addon: nil, type: $0.isMovies ? "movie" : "series", items: $0.items.map(TitleRef.init), key: $0.key, whole: true) }
        }
        async let one = trakt == nil ? [] : await b.lists.lists.traktShelves(b.browsing, watchlist: b.lists.onTrakt)
        async let two = simkl == nil ? [] : try? await b.lists.lists.simklShelves(b.browsing, want, today: today)
        let (a, z) = await (one, two)
        guard app.active?.syncId == p.syncId, !Task.isCancelled else { return }
        // Nothing at all is what it looks like when Trakt couldn't be asked.
        if let trakt, !a.isEmpty { keep(p, .trakt, Kept(name: trakt.username ?? "", rows: rows(a))) }
        if let simkl, let z { keep(p, .simkl, Kept(name: simkl.username ?? "", rows: rows(z))) }
        await app.trackersOnHome(byItself: byItself)
    }

    /// A profile that is gone: its rows, and Simkl's list as it was read.
    func forget(profile: String) {
        for k in files.keys where k == "rows.\(profile)" || k.hasPrefix("simkl.\(profile).") { files.remove(k) }
    }

    /// The sign-in was taken away: nothing of it stays.
    func forget(_ t: Tracker) async {
        if let p = app.active { keep(p, t, nil) }
        made = nil
        if t == .simkl { await today.clear() }
    }
}

extension SimklShelves {
    func shows(_ key: String) -> Bool {
        switch key {
        case "simkl-watching-shows": showsWatching
        case "simkl-watching-anime": animeWatching
        case "simkl-plantowatch-movies": moviesPlanned
        case "simkl-plantowatch-shows": showsPlanned
        case "simkl-plantowatch-anime": animePlanned
        case "simkl-upcoming": upNext
        case "simkl-trending": trending
        default: true
        }
    }
}

extension ShelfRow {
    var isTracked: Bool { id.hasPrefix("trakt-") || id.hasPrefix("simkl-") }
    /// What the profile chose itself: a collection, or a tracker's list.
    var isOwnList: Bool { isTracked || id.hasPrefix("collection-") }
    var trackedChoice: HomeChoice { HomeChoice(key: key ?? id, name: title, addon: id.hasPrefix("trakt-") ? "Trakt" : "Simkl") }
}

extension AppModel {
    /// Trakt's and Simkl's rows have come, or are different: into Home where they stand, after what is pinned.
    func trackersOnHome(byItself: Bool = false) async {
        let who = active?.syncId, next = await extras.trackerRows.shelves()
        guard who == active?.syncId, who == rowsOf, next != allRows.filter(\.isTracked), !allRows.isEmpty else { return }
        let had = Set(allRows.filter(\.isTracked).map { $0.key ?? $0.id }), at = trackedAt
        allRows.removeAll(where: \.isTracked)
        allRows.insert(contentsOf: next, at: min(at, allRows.count))
        center.homeChoices.removeAll { had.contains($0.key) }
        center.homeChoices.insert(contentsOf: next.map(\.trackedChoice), at: min(at, center.homeChoices.count))
        arrangeRows(byItself: byItself)
    }
}
