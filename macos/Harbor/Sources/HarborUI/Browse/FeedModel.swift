import HarborKit
import Observation
import SwiftUI

/// A page of rows as it stands on screen. The rows come in any order and take titles from each
/// other as they do; what is shown waits until the page is whole, and from then on nothing that is
/// on screen moves: what comes later goes below, or at the end of its row.
@MainActor
@Observable
final class FeedModel {
    struct Row: Identifiable, Equatable {
        var key: String
        var title: String
        var kicker: String?
        var addon: String?
        var items: [TitleRef]
        var ranked: Bool
        var hasMore: Bool
        /// It couldn't be had, and says so in its place.
        var failed = false
        var retrying = false
        var id: String { key }

        /// Numbered one to ten, the see-all page having the rest (anime.tsx). Movies' and Shows' own is made of ten.
        var isTen: Bool { ranked && items.count >= 10 }
        var shown: [TitleRef] { isTen ? Array(items.prefix(10)) : items }
        /// "Top Series on MAL" with its numbers is "Top 10 Series on MAL".
        func called(_ name: String) -> String {
            isTen && key != "top10" ? tr("Top 10 {name}", ["name": name.replacing(/(?i)^Top[\s-]*/, with: "")]) : name
        }

        init(_ r: BrowseRow) {
            key = r.key
            // A collection's and an addon's row keep the name their owner gave them.
            title = r.key.hasPrefix("collection-") || r.key.hasPrefix("addon:") ? r.title : RowNames.person(r) ?? RowNames.shown(r.title)
            kicker = r.kicker.map { RowNames.shown($0) }
            addon = r.addon
            items = r.items.map(TitleRef.init)
            ranked = r.ranked
            hasMore = r.hasMore
        }
    }

    enum State: Equatable { case loading, ready, empty, failed(BrowseFailure) }

    private(set) var state = State.loading
    private(set) var hero: [TitleRef] = []
    private(set) var rows: [Row] = []
    /// Rows that couldn't be had, though the page has others, where they don't say so themselves.
    private(set) var missing = 0
    /// Everything that was asked has answered, or won't: `state` is ready with a few rows long before on a slow line.
    private(set) var settled = false
    @ObservationIgnored private let loader: RowsLoader
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var began = Date.distantFuture
    @ObservationIgnored private var leading: [Row] = []

    /// How long the page waits to be whole before it shows what there is.
    @ObservationIgnored private let patience: TimeInterval

    /// The title under the id addons know it by: its logo is kept under that one.
    @ObservationIgnored private let resolve: (TitleRef) async -> TitleRef

    /// Whether a row that failed keeps its place and says so.
    @ObservationIgnored private let tells: Bool

    init(_ loader: RowsLoader, tells: Bool = false, patience: TimeInterval = 3.5, resolve: @escaping (TitleRef) async -> TitleRef = { $0 }) { self.loader = loader; self.tells = tells; self.patience = patience; self.resolve = resolve }

    /// A row made of what the page's others hold.
    struct Made {
        let row: BrowseRow
        /// The rows it stands after, by the beginning of their names.
        let after: String
        let from: (RowsLoader) async -> [Meta]
    }
    @ObservationIgnored var made: Made?
    @ObservationIgnored private var madeOf = 0
    @ObservationIgnored private var madeWhole = false

    /// Until the page is whole the row is made anew as others come; then new titles go to its end.
    private func make(_ page: BrowsePage) async {
        let count = page.rows.reduce(0) { $0 + $1.items.count }
        guard let made, state == .ready, count != madeOf || page.state == .ready && !madeWhole else { return }
        madeOf = count
        let found = await made.from(loader).map(TitleRef.init)
        guard !found.isEmpty else { return }
        if let i = rows.firstIndex(where: { $0.key == made.row.key }) {
            let had = Set(rows[i].items.map(\.id))
            let next = madeWhole ? rows[i].items + found.filter { !had.contains($0.id) } : found
            if next != rows[i].items { withAnimation(Motion.quick) { rows[i].items = next } }
        } else {
            var row = Row(made.row)
            row.items = found
            withAnimation(Motion.screen) { rows.insert(row, at: rows.lastIndex { $0.key.hasPrefix(made.after) }.map { $0 + 1 } ?? min(leading.count, rows.count)) }
        }
        if page.state == .ready { madeWhole = true }
    }

    func start() {
        guard running == nil else { return }
        began = Date()
        running = Task { [weak self, loader, settled] in
            let updates = await loader.updates()
            let work = Task { if !settled { _ = await loader.load() } }
            for await page in updates {
                // More titles for a page that is being scrolled wait for it to rest, though not for long.
                if self?.state == .ready { await CardNav.rest(within: .seconds(1)) }
                guard let self else { work.cancel(); return }
                self.take(page)
                await self.make(page)
            }
            work.cancel()
        }
    }

    func retry() {
        state = rows.isEmpty ? .loading : state
        began = Date()
        Task { [loader] in _ = await loader.retry() }
    }

    /// One row alone, from its own place.
    func retry(_ key: String) {
        guard let i = rows.firstIndex(where: { $0.key == key }), rows[i].failed, !rows[i].retrying else { return }
        withAnimation(Motion.quick) { rows[i].retrying = true }
        Task { [weak self, loader] in
            let came = await loader.retry(key)
            guard !came, let self, let i = self.rows.firstIndex(where: { $0.key == key }) else { return }
            withAnimation(Motion.quick) { self.rows[i].retrying = false }
        }
    }

    func more(_ key: String) {
        guard rows.first(where: { $0.key == key })?.hasMore == true else { return }
        Task { [loader] in await loader.more(key) }
    }

    /// The same, for who waits for it: what came of it, also where the row's own shelf had asked already.
    func next(_ key: String) async -> RowsLoader.More {
        rows.first { $0.key == key }?.hasMore == true ? await loader.more(key, joining: true) : .end
    }

    /// This one is the page asked for anew: what it can't get stays as `old` had it.
    func follows(_ old: FeedModel) async {
        if leading.isEmpty { leading = old.leading }
        await loader.follows(old.loader)
    }

    /// Another took its place: nothing more is waited for, once no page shows it.
    func stop() { replaced = true; rest() }
    @ObservationIgnored private var replaced = false
    @ObservationIgnored private var pages = 0

    /// A page that shows it comes and goes.
    func shows(_ on: Bool) {
        pages += on ? 1 : -1
        if on { start() } else { rest() }
    }

    private func rest() {
        guard replaced, pages == 0 else { return }
        running?.cancel()
        running = nil
    }

    /// Rows from elsewhere, over the page's own.
    func lead(_ list: [BrowseRow]) {
        leading = list.map(Row.init)
        if state == .ready { withAnimation(Motion.screen) { rows = leading + rows.filter { r in !leading.contains { $0.key == r.key } } } }
    }

    /// The big picture's titles chosen anew, the best first, from what was found for it.
    @ObservationIgnored var again: (() -> [Meta])?

    /// What was watched leaves the big picture and the next best come after the rest. Not `keeping`,
    /// as the page is come to, all of it is chosen anew.
    func rechoose(keeping: Bool) {
        guard !hero.isEmpty, let list = again?(), !list.isEmpty else { return }
        let known = Dictionary(hero.map { ($0.id, $0) }) { a, _ in a }, may = Set(list.map(\.id))
        let kept = keeping ? hero.filter { may.contains($0.id) } : [], had = Set(kept.map(\.id))
        if keeping, kept.count == hero.count { return }
        let next = kept + list.lazy.filter { !had.contains($0.id) }.prefix(Self.pictures - kept.count).map { known[$0.id] ?? TitleRef($0) }
        guard next != hero else { return }
        withAnimation(.easeInOut(duration: 0.8)) { hero = next }
        logos()
    }

    private static let pictures = 8

    private func logos() {
        Task { [weak self, resolve, hero] in
            for (i, t) in hero.enumerated() where t.logoArt == nil {
                let logo = await resolve(t).logoArt
                guard let self, self.hero.indices.contains(i) else { return }
                if let logo { withAnimation(Motion.quick) { self.hero[i].logo = logo } }
            }
        }
    }

    /// Everything that was asked failed; rows from elsewhere may stand there all the same.
    @ObservationIgnored private(set) var gotNothing = false

    private func take(_ page: BrowsePage) {
        if case .failed = page.state { gotNothing = true } else { gotNothing = false }
        let whole = page.state != .loading
        defer { if whole != settled { settled = whole } }
        if page.state == .loading, state == .loading, Date().timeIntervalSince(began) < patience || page.rows.count < 3 { return }
        // With nothing else to show, the page says it once.
        let said = tells && !page.rows.isEmpty, failed = Set(said ? page.missing : [])
        missing = said ? 0 : page.missing.count
        var next = (said ? page.whole : page.rows).map { r in var row = Row(r); row.failed = failed.contains(r.key) && r.items.isEmpty; return row }
        if state == .ready {
            let shown = Dictionary(rows.map { ($0.key, $0) }) { a, _ in a }
            let here = Dictionary(next.map { ($0.key, $0) }) { a, _ in a }
            next = rows.compactMap { old in
                guard var now = here[old.key] else { return old.failed ? nil : old }
                if now.failed { return old }
                let had = Set(old.items.map(\.id))
                now.items = old.items + now.items.filter { !had.contains($0.id) }
                return now
            } + next.filter { shown[$0.key] == nil }
        } else {
            next = leading + next
        }
        if next != rows { rows = next }
        if hero.isEmpty, !page.hero.isEmpty { hero = page.hero.prefix(Self.pictures).map(TitleRef.init); logos() }
        let to: State = switch page.state {
        case .loading: next.isEmpty ? .loading : .ready
        case .ready: .ready
        case .empty: next.isEmpty ? .empty : .ready
        case .failed(let why): next.isEmpty ? .failed(why) : .ready
        }
        if to != state { state = to }
    }
}
