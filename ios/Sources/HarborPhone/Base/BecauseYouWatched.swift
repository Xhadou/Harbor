import HarborKit
import SwiftUI

/// Home's row of what is like the title watched last: what it is made of, and where it stands.
enum Because {
    static let key = "because-you-watched"
    /// With fewer it says nothing, and the title before is tried.
    static let least = 5
    static let tries = 3
    private static let most = 20

    static func ref(_ e: LibraryEntry) -> TitleRef { TitleRef(id: e.item.id, type: e.item.type, name: e.item.name, poster: e.item.poster) }

    /// The titles it can be about, newest first.
    static func seeds(_ history: [LibraryEntry], held: Set<Place>) -> [LibraryEntry] {
        var had = Set<String>()
        return Array(history.sorted { ($0.date ?? 0) > ($1.date ?? 0) }.filter { !ref($0).held(by: held) && had.insert($0.id).inserted }.prefix(tries))
    }

    static func picks(_ recommended: [TitleRef], seed: String, seen: SeenTitles, held: Set<Place>) -> [TitleRef] {
        var had: Set<String> = [seed]
        let out = recommended.filter { t in !t.held(by: held) && !seen.has(Meta(id: t.id, type: t.type, name: t.name)) && had.insert(t.id).inserted }
        return out.count < least ? [] : Array(out.prefix(most))
    }

    /// Where the profile hasn't placed it: after the first row of titles that isn't numbered.
    static func place(_ parts: [HomePart], look: HomeArrangement) -> [HomePart] {
        guard !look.order.contains(key), let at = parts.firstIndex(where: { $0.id == key }) else { return parts }
        var out = parts
        let mine = out.remove(at: at)
        let first = out.firstIndex { if case .row(let r) = $0 { r.ranked != true } else { false } }
        out.insert(mine, at: first.map { $0 + 1 } ?? out.count)
        return out
    }
}

/// The row as it was read, and what it is about.
@MainActor
enum BecauseRow {
    /// Anything of this changing, it is read again.
    struct Asked: Hashable {
        var who: String, seeds: [String], held: Set<Place>, words: String, key: String
        /// Home's rows are read, and this one is among them: read anew, they come without it.
        var loaded: Bool, standing: Bool
        /// With the network back, one that couldn't be read is asked for again.
        var online = true
        /// What decides what is in it.
        var same: [String] { [who, words, key] + seeds + held.map(\.rawValue).sorted() }
    }

    private static var had: (same: [String], rows: [ShelfRow])?
    /// Each profile's title in the heading: a lock that holds it takes the row away at once.
    private static var about: [String: TitleRef] = [:]

    static func asked(_ app: AppModel) -> Asked? {
        guard let b = app.browse, !b.isKid, b.hasKey, app.curatesHome, let key = b.tmdbKey, let who = app.active?.syncId else { return nil }
        let held = app.heldTitles
        return Asked(who: who, seeds: Because.seeds(b.library.history, held: held).map(\.id), held: held, words: Words.current.language, key: key,
                     loaded: !app.allRows.isEmpty, standing: app.allRows.contains { $0.id == Because.key }, online: Reach.shared.on)
    }

    /// The row as it may be shown now.
    static func shown(_ row: ShelfRow, _ app: AppModel) -> ShelfRow? {
        let held = app.heldTitles
        if let seed = about[app.active?.syncId ?? ""], seed.held(by: held) { return nil }
        var row = row
        row.items.removeAll { $0.held(by: held) }
        return row.items.isEmpty ? nil : row
    }

    static func read(_ app: AppModel) async {
        guard let asked = asked(app), asked.loaded, let b = app.browse else { return }
        if let had, had.same == asked.same {
            if !asked.standing, !had.rows.isEmpty { take(had.rows, app) }
            return
        }
        var rows: [ShelfRow] = [], seed: TitleRef?, answered = asked.seeds.isEmpty
        for entry in Because.seeds(b.library.history, held: asked.held) {
            let ref = Because.ref(entry)
            guard let extras = await b.tmdb.extras(asked.key, Meta(id: ref.id, type: ref.type, name: ref.name), region: b.browsing.options.region, options: b.browsing.options) else { continue }
            answered = true
            let picks = Because.picks(extras.related.prefix(extras.recommended).map(TitleRef.init), seed: ref.id, seen: b.seen, held: asked.held)
            guard let first = picks.first else { continue }
            rows = [ShelfRow(id: Because.key, title: tr("Because you watched {title}", ["title": ref.name]), addon: nil, type: first.type, items: picks, key: Because.key, whole: true)]
            seed = ref
            break
        }
        // Another profile's by now, or nobody could be asked: what stands is left.
        guard !Task.isCancelled, Self.asked(app)?.same == asked.same, answered else { return }
        had = (asked.same, rows)
        about[asked.who] = seed
        take(rows, app)
    }

    private static func take(_ rows: [ShelfRow], _ app: AppModel) {
        app.homeTakes(rows, in: { $0 == Because.key }, last: true)
    }
}
