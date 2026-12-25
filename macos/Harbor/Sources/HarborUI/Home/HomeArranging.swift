import HarborKit
import SwiftUI

extension [RowSpec] {
    /// Without the rows this app's Home doesn't have (`System.notOnHome`).
    @MainActor var onHome: [RowSpec] { filter { !System.notOnHome.contains($0.key) } }
}

extension AppModel {
    var curatesHome: Bool { setting("homeMode")?.string != "classic" }

    func curatedRows() async -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return [] }
        let specs = b.browsing.homeRows(), hidden = homeArrangement.hidden
        // The ones this Home doesn't have are only offered, so that they keep their place among the others.
        let lists = Dictionary(zip(specs.onHome.map(\.key), await b.browsing.firstTitles(specs.onHome))) { a, _ in a }
        return specs.compactMap { s in
            var seen = Set<String>()
            let items = (lists[s.key] ?? []).filter { seen.insert($0.id).inserted }.prefix(30).map(TitleRef.init)
            guard !items.isEmpty || hidden.contains(s.key) || System.notOnHome.contains(s.key) else { return nil }
            return ShelfRow(id: s.key, title: tr(s.title), addon: nil, type: items.first?.type ?? "movie", items: Array(items), key: s.key,
                            whole: CuratedHome.repeating.contains(s.key) ? true : nil)
        }
    }

    /// The curated Home: the first row leads as its Top 10, and no title stands in two rows.
    func curatedRowsFinished(_ rows: [ShelfRow], _ look: HomeArrangement) -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return rows }
        var rows = rows
        func own(_ r: ShelfRow) -> Bool { !r.isTitles || r.isOwnList || r.addon == tr("Pinned") || LaterHome.isLater(r.id) }
        if !look.hidden.contains("top10"), let i = rows.firstIndex(where: { !own($0) }), rows[i].items.count >= 10, rows[i].ranked != true {
            let r = rows[i]
            rows[i] = ShelfRow(id: r.id, title: Self.topTen(r.title), addon: r.addon, type: r.type, items: Array(r.items.prefix(10)), key: r.key, ranked: true, whole: true)
        }
        let all = flag("homeShowAllAddonRows")
        return CuratedHome.apart(rows, id: { $0.items.map(\.id) }, whole: { own($0) || $0.whole == true || $0.ranked == true || all && !$0.id.hasPrefix("tmdb-") && !$0.id.hasPrefix("cinemeta-") }) { r, seen in
            var r = r
            r.items.removeAll { seen.contains($0.id) }
            return r
        }
    }

    private static func topTen(_ title: String, _ words: Words = .current) -> String {
        title.localizedCaseInsensitiveContains("top") ? title : words.text("Top 10 {name}", ["name": title])
    }

    /// Home's rows by their names in `words`: they are kept as they were loaded, for the next launch too, and loading them anew takes a while.
    /// `old` is what was spoken until now.
    func nameRows(_ words: Words = .current, after old: Words? = nil) {
        var names = extras.trackerRows.names(words)
        names[MyList.row] = words.text("My Watchlist")
        if let b = browse?.browsing { for s in b.homeRows() + b.homeAnime() + b.homeLanguageRows("ar") + b.homeLanguageRows("ru") { names[s.key] = words.text(s.title) } }
        for a in addons + [Self.cinemeta] { for c in a.catalogs { names[HomeArrangement.key(addonId: a.id.isEmpty ? a.base : a.id, type: c.type, catalog: c.id)] = Self.rowTitle(c, words) } }
        let labels = Dictionary(old.map { o in ["Pinned", "Your collections", "My Groups"].map { (o.text($0), words.text($0)) } } ?? []) { a, _ in a }
        func named(_ r: ShelfRow) -> ShelfRow {
            var r = r
            if let n = names[r.key ?? r.id] { r.title = n }
            r.addon = r.addon.map { labels[$0] ?? $0 }
            return r
        }
        let choices = center.homeChoices.map { HomeChoice(key: $0.key, name: names[$0.key] ?? $0.name, addon: $0.addon.map { labels[$0] ?? $0 }) }
        if choices != center.homeChoices { center.homeChoices = choices }
        if !allRows.isEmpty, rowsOf == active?.syncId {
            let rows = allRows.map(named)
            if rows != allRows { allRows = rows; arrangeRows() }
            return
        }
        // Those of the last run, arranged already.
        let look = homeArrangement
        let rows = home.rows.map { r in
            let key = r.key ?? r.id
            guard look.renamed[key] == nil else { return r }
            var n = named(r)
            if r.ranked == true, !look.numerals.contains(key), names[key] != nil { n.title = Self.topTen(n.title, words) }
            return n
        }
        if rows != home.rows { home.rows = rows }
    }

    /// Home's parts that a setting changes without loading it anew.
    func homeFollows(_ keys: Set<String>, byItself: Bool = false) {
        if !keys.isDisjoint(with: ["cwAdvanceNext", "cwHideCaughtUp", "animeCwEnd", "cwSources"]) { refreshContinue() }
        if keys.contains("cwSnapshotRetentionDays") { frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs()); framesChanged() }
        if keys.contains("homeNewEpisodes"), let p = active { Task { await findNewEpisodes(p, byItself: byItself) } }
    }

    /// The cards ask for their pictures again.
    func framesChanged() { withAnimation(Motion.quick) { framesTurn += 1 } }

    // MARK: New episodes

    /// `anew`: the shows' pages are asked for whatever their age.
    func findNewEpisodes(_ p: Profile, byItself: Bool = false, anew: Bool = false) async {
        frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs())
        guard flag("homeNewEpisodes"), !p.kid, !homeArrangement.hidden.contains("new-episodes") else {
            if !newEpisodes.isEmpty { withAnimation(Motion.quick) { newEpisodes = [] } }
            return
        }
        let places = privateWatching ? await vault.privatePlaces(p.syncId) : library.filter { !$0.removed || $0.temp }
        let shows = Array(places.filter { $0.type == "series" && $0.id.hasPrefix("tt") && $0.state?.lastWatched ?? $0.mtime != "" }.prefix(NewEpisodes.maxSeries))
        let pages = await showPages(shows, anew: anew)
        var seen: [String: Set<String>] = [:]
        for s in shows { if let m = pages[s.id] { seen[s.id] = await watched(m, place: s).episodes } }
        let gone = NewEpisodes.dismissed(store, owner: p.syncId)
        let watched = seen
        let found = await NewEpisodes.find(shows, now: nowMs(), episodesOf: { i in pages[i.id].map { ShowEpisodes(videos: $0.videos, poster: $0.poster) } }) { @Sendable i, _ in watched[i.id] ?? [] }
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        show(found.filter { !gone.contains($0.key) }, byItself: byItself)
    }

    func dismissEpisodes(_ keys: [String]) {
        guard let p = active else { return }
        NewEpisodes.dismiss(store, owner: p.syncId, keys: keys)
        owedEpisodes?.removeAll { keys.contains($0.key) }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes.removeAll { keys.contains($0.key) } }
    }

    func play(_ e: NewEpisode) { launch(SourcesRequest(title: e.show, videoId: e.videoId, startMs: nil)) }

    func openEpisode(_ e: NewEpisode, from rect: CGRect?) {
        asked = (e.seriesId, e.videoId)
        open(e.show, from: rect.map { PageOrigin(rect: $0, art: e.still ?? e.poster, aspect: 9 / 16) })
    }
}

extension NewEpisode: Identifiable {
    public var id: String { key }
    var show: TitleRef { TitleRef(id: seriesId, type: "series", name: seriesName, poster: poster) }
}

extension HomeArrangement.Part {
    @MainActor var name: String {
        switch self {
        case .hero: tr("Featured hero")
        case .again: tr("Continue Watching")
        case .newEpisodes: tr("New Episodes")
        case .topTen: tr("Top 10 Trending This Week")
        case .collections: tr("Collections")
        }
    }
}

extension AppModel {
    /// The big picture, unless it is hidden or Home is Stremio's plain one.
    var shownHero: [TitleRef] { curatesHome && homeArrangement.shows(.hero) ? home.hero : [] }
    /// Whether Continue Watching stands over the big picture, or over the rows where there is none.
    var continueLeads: Bool { homeArrangement.continueFirst && !shownHero.isEmpty && (homeArrangement.shows(.again) && continues(.titles) || !newEpisodes.isEmpty) }
    /// The film series come after the Top 10, or before every row where there is none.
    var seriesPlace: Int {
        let look = homeArrangement
        return home.rows.firstIndex { $0.ranked == true && !look.numerals.contains($0.key ?? $0.id) }.map { $0 + 1 } ?? 0
    }
}
