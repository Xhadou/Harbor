import HarborKit
import SwiftUI

/// Home's own rows beside the addons' and the curated ones: the profile's "My Watchlist", the cinema
/// of the language the app speaks, and anime, which MyAnimeList gives a page at a time and so comes last.
@MainActor
final class LaterHome {
    private unowned let app: AppModel
    /// Whose `anime` and `tongue` are, and in which words.
    private var of = ""
    private(set) var anime: [ShelfRow] = []
    private var animeAt = Date.distantPast
    private var tongue: (at: Date, rows: [ShelfRow]) = (.distantPast, [])
    private var listed: (who: String, list: MyList)?

    init(app: AppModel) { self.app = app }

    private func enter(_ b: BrowseSession) {
        let now = "\(b.profile.syncId)|\(Words.current.language)|\(b.browsing.options.animeNaming)|\(b.browsing.options.language)|\(b.browsing.options.hideAdult)"
        guard now != of else { return }
        // The last visit's rows hold the place until they were asked for anew.
        let names = Dictionary(b.browsing.homeAnime().onHome.map { ($0.key, tr($0.title)) }) { a, _ in a }
        anime = of.isEmpty && app.curatesHome ? app.home.rows.compactMap { r in names[r.id].map { var r = r; r.title = $0; r.ranked = nil; return r } } : []
        (of, animeAt, tongue) = (now, .distantPast, (.distantPast, []))
    }

    private func shelf(_ s: RowSpec, _ list: [Meta]) -> ShelfRow {
        ShelfRow(id: s.key, title: tr(s.title), addon: nil, type: list.first?.type ?? "movie", items: list.map(TitleRef.init), key: s.key, whole: true)
    }

    static func isLater(_ id: String) -> Bool { id == MyList.row || ["arabic-", "russian-", "anime-", "because-"].contains(where: id.hasPrefix) }
    /// Rows that stand over the profile's list.
    static func isOver(_ r: ShelfRow) -> Bool { !r.isTitles || r.id.hasPrefix("collection-") || r.addon == tr("Pinned") || r.id.hasPrefix("arabic-") || r.id.hasPrefix("russian-") }

    /// Those over the page's other rows: the language's, asked for at most every five minutes, then the list.
    func top() async -> [ShelfRow] {
        guard let b = app.browse, !b.isKid else { return [] }
        enter(b)
        let specs = app.curatesHome ? b.browsing.homeLanguageRows(Words.current.language) : []
        if specs.isEmpty { tongue = (.distantPast, []) } else if Date().timeIntervalSince(tongue.at) > 300 || tongue.rows.isEmpty {
            let who = of, lists = await b.browsing.firstTitles(specs)
            guard who == of else { return [] }
            let rows = zip(specs, lists).filter { !$1.isEmpty }.map(shelf)
            if !rows.isEmpty { tongue = (Date(), AppModel.filled(rows, tongue.rows.filter { r in specs.contains { $0.key == r.id } })) }
        }
        return tongue.rows + mine
    }

    /// Anime, once Home stands; the rows it had stay until then, and six hours without being asked for but `anew`.
    func loadAnime(byItself: Bool = false, anew: Bool = false) async {
        guard let b = app.browse, !b.isKid else { return }
        enter(b)
        let hidden = app.homeArrangement.hidden
        let specs = app.curatesHome ? b.browsing.homeAnime() : [], want = specs.filter { !hidden.contains($0.key) }
        guard anew || Date().timeIntervalSince(animeAt) > 21_600 || Set(want.map(\.key)) != Set(anime.map(\.id)) else { return }
        let who = of
        var next: [ShelfRow] = []
        for s in want {
            // Offered for its place alone.
            if System.notOnHome.contains(s.key) { next.append(shelf(s, [])); continue }
            let list = (try? await s.fetch(1)) ?? []
            guard !Task.isCancelled, who == of else { return }
            if !list.isEmpty { next.append(shelf(s, list)) } else if let had = anime.first(where: { $0.id == s.key }) { next.append(had) }
        }
        animeAt = Date()
        guard next != anime else { return }
        anime = next
        app.homeTakes(anime, in: { $0.hasPrefix("anime-") }, last: true, byItself: byItself)
    }

    /// What Settings offer to arrange though it isn't loaded: rows that are hidden.
    var hiddenChoices: [HomeChoice] {
        guard let b = app.browse, !b.isKid, app.curatesHome else { return [] }
        let hidden = app.homeArrangement.hidden
        return b.browsing.homeAnime().filter { hidden.contains($0.key) }.map { HomeChoice(key: $0.key, name: tr($0.title), addon: nil) }
    }

    // MARK: My List

    private var list: MyList {
        guard let p = app.active?.syncId else { return MyList(nil) }
        if let l = listed, l.who == p { return l.list }
        let l = MyList(app.store.string(MyList.key(p)))
        listed = (p, l)
        return l
    }

    private var mine: [ShelfRow] {
        let items = list.titles
        return items.isEmpty ? [] : [ShelfRow(id: MyList.row, title: tr("My Watchlist"), addon: nil, type: "movie", items: items.map(TitleRef.init), key: MyList.row, whole: true)]
    }

    func has(_ t: TitleRef) -> Bool { list.has(t.id) }

    func put(_ t: TitleRef, _ on: Bool) {
        guard let p = app.active, !p.kid else { return }
        var next = list
        next.set(Meta(id: t.id, type: t.type, name: t.name, poster: t.poster), on)
        listed = (p.syncId, next)
        app.store.set(next.text, for: MyList.key(p.syncId))
        app.homeTakes(mine, in: { $0 == MyList.row }, last: false)
        app.say(on ? tr("Added to \"{name}\"", ["name": tr("My List")]) : tr("Removed from \"{name}\"", ["name": tr("My List")]), "rectangle.stack")
    }

    /// A back-up was put back.
    func reread() { listed = nil }
}
