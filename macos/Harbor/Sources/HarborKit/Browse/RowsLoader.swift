import Foundation

/// A row a page can have, and where its titles come from; pages count from 1.
public struct RowSpec: Sendable {
    public let key: String
    public let title: String
    /// A line over the title, on Discover.
    public let kicker: String?
    /// The addon whose catalogue it is.
    public let addon: String?
    /// Numbered 1, 2, 3.
    public let ranked: Bool
    /// The profile put it here itself (a pinned catalogue, a collection): shown whole, whatever else shows its titles.
    let own: Bool
    /// It may show what other rows show.
    let repeats: Bool
    let pages: Bool
    /// The rows it shares its titles with, where `RowRules.Repeats.franchise` keeps them apart.
    var pool = ""
    public let fetch: @Sendable (Int) async throws -> [Meta]

    public init(
        _ key: String, _ title: String, kicker: String? = nil, addon: String? = nil, ranked: Bool = false, own: Bool = false, repeats: Bool = false, pages: Bool = true,
        fetch: @escaping @Sendable (Int) async throws -> [Meta]
    ) {
        self.key = key; self.title = title; self.kicker = kicker; self.addon = addon; self.ranked = ranked; self.own = own
        self.repeats = repeats || own; self.pages = pages; self.fetch = fetch
    }
}

public struct BrowseRow: Hashable, Sendable, Identifiable {
    public let key: String
    public var title: String
    public var kicker: String?
    public var addon: String?
    public var items: [Meta]
    public var ranked: Bool
    /// Scrolled to its end, the row has more to ask for: `RowsLoader.more(key)`.
    public var hasMore: Bool
    public var id: String { key }

    public init(key: String, title: String, kicker: String? = nil, addon: String? = nil, items: [Meta], ranked: Bool = false, hasMore: Bool = false) {
        self.key = key; self.title = title; self.kicker = kicker; self.addon = addon; self.items = items; self.ranked = ranked; self.hasMore = hasMore
    }
}

/// A page as far as it has loaded.
public struct BrowsePage: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// Rows may already be there; more are on their way.
        case loading
        case ready
        /// Everything answered and there is nothing to show.
        case empty
        case failed(BrowseFailure)
    }
    public var hero: [Meta] = []
    public var rows: [BrowseRow] = []
    public var state: State = .loading
    /// Rows that couldn't be loaded: `RowsLoader.retry()` asks for them again.
    public var missing: [String] = []
    /// The same, empty, each with how many of `rows` stand before its place.
    public struct Gap: Hashable, Sendable { public var row: BrowseRow; public var at: Int }
    public var gaps: [Gap] = []

    public init(hero: [Meta] = [], rows: [BrowseRow] = [], state: State = .loading, missing: [String] = [], gaps: [Gap] = []) {
        self.hero = hero; self.rows = rows; self.state = state; self.missing = missing; self.gaps = gaps
    }

    /// `rows` with the gaps in their places.
    public var whole: [BrowseRow] {
        var out = rows
        for g in gaps.reversed() { out.insert(g.row, at: min(g.at, out.count)) }
        return out
    }
}

/// How a page's rows live together.
public struct RowRules: Sendable {
    public enum Repeats: Sendable {
        /// A title shows once on the page, in the first row that has it (Movies, Kids).
        case once
        /// Rows may repeat each other, not the big picture (Shows).
        case notHero
        /// Once, but a row short of `least` is topped up from its own list; `first` choose before the others (Discover).
        case topUp(least: Int, first: [String])
        /// A show and its later seasons are one title, shown once within each pool of rows (Anime).
        case franchise
        case any
    }
    public var repeats: Repeats
    /// A row left with fewer is not shown.
    public var least: Int
    public var most: Int
    /// A first page this long has a second.
    public var fullPage: Int
    /// With ten titles or more, the row "trending" becomes this numbered one.
    public var topTen: String?
    /// The pages past which a row stops.
    public var mostPages: Int
    /// A page with fewer is the row's last.
    public var leastPage: Int
    /// A row left shorter than this by the others gets its next pages at once.
    public var fill: Int

    public init(repeats: Repeats = .once, least: Int = 4, most: Int = 30, fullPage: Int = 14, topTen: String? = nil, mostPages: Int = .max, leastPage: Int = 1, fill: Int = 0) {
        self.repeats = repeats; self.least = least; self.most = most; self.fullPage = fullPage; self.topTen = topTen; self.mostPages = mostPages; self.leastPage = leastPage; self.fill = fill
    }
}

/// Loads a page of rows: all are asked at once and each is shown, in its place, as it comes
/// (movies.tsx, shows.tsx, kids.tsx, discover.tsx). `updates()` gives the page now and after
/// every change; `load()` returns when the first pages are in. Cancelling the task that called
/// `load` stops it.
public actor RowsLoader {
    private struct Loaded { var items: [Meta], page: Int, hasMore: Bool }

    /// What asking for a row's next page came to.
    public enum More: Hashable, Sendable {
        /// So many titles more stand in the row: none where others on the page had them all.
        case came(Int)
        case failed
        /// It is being fetched already, for somebody else.
        case busy
        /// The row has no more to give.
        case end
    }

    /// What the page is made of, whatever stands in for it now.
    private let made: [RowSpec]
    private var specs: [RowSpec]
    /// Used instead when none of `specs` gave anything: Cinemeta's lists where TMDB can't be asked.
    private let fallback: [RowSpec]
    private let rules: RowRules
    private let hero: @Sendable () async throws -> [Meta]
    private let fallbackHero: @Sendable () async throws -> [Meta]

    private var rows: [String: Loaded] = [:]
    private var failures: [String: BrowseFailure] = [:]
    private var shownHero: [Meta] = []
    private var state: BrowsePage.State = .loading
    private var busy: Set<String> = []
    private var waiting: [String: [CheckedContinuation<More, Never>]] = [:]
    /// What the page had before it was asked for anew, the rows of it that stand in here, and what this loader couldn't get of them.
    private var before: (rows: [String: Loaded], hero: [Meta]) = ([:], [])
    private var stood: Set<String> = []
    private var owed: [String: BrowseFailure] = [:]
    private var listeners: [Int: AsyncStream<BrowsePage>.Continuation] = [:]
    private var nextListener = 0

    public init(
        _ specs: [RowSpec], rules: RowRules = RowRules(), fallback: [RowSpec] = [],
        hero: @escaping @Sendable () async throws -> [Meta] = { [] }, fallbackHero: @escaping @Sendable () async throws -> [Meta] = { [] }
    ) {
        made = specs; self.specs = specs; self.rules = rules; self.fallback = fallback; self.hero = hero; self.fallbackHero = fallbackHero
    }

    public var page: BrowsePage {
        let shown = arrange(specs.compactMap { s in rows[s.key].map { (s, $0.items, $0.hasMore) } }, hero: shownHero, rules: rules)
        let failed = specs.enumerated().filter { failures[$0.element.key] != nil }
        // A row under another name ("top10") stands before them all.
        let places = failed.isEmpty ? [:] : Dictionary(specs.enumerated().map { ($0.element.key, $0.offset) }) { a, _ in a }
        return BrowsePage(hero: shownHero, rows: shown, state: state, missing: failed.map(\.element.key), gaps: failed.map { i, s in
            .init(row: BrowseRow(key: s.key, title: s.title, kicker: s.kicker, addon: s.addon, items: [], ranked: s.ranked), at: shown.prefix { (places[$0.key] ?? -1) < i }.count)
        })
    }

    /// What the page's own rows have, as it came, before they took titles from each other.
    public func held(_ of: @Sendable (String) -> Bool) -> [Meta] { specs.filter { !$0.own && of($0.key) }.flatMap { rows[$0.key]?.items ?? [] } }

    /// Before `load`, for a page asked for anew: what this loader can't get stays as the old one had it, once
    /// anything has come at all.
    public func follows(_ old: RowsLoader) async { before = await old.had }
    private var had: (rows: [String: Loaded], hero: [Meta]) { (rows, shownHero) }

    private func standIn() {
        guard rows.keys.contains(where: { !stood.contains($0) }) else { return }
        for k in owed.keys where rows[k] == nil { rows[k] = before.rows[k]; stood.insert(k) }
        if shownHero.isEmpty, heroOwed { shownHero = before.hero }
    }
    private var heroOwed = false

    public func updates() -> AsyncStream<BrowsePage> {
        let (stream, out) = AsyncStream.makeStream(of: BrowsePage.self, bufferingPolicy: .bufferingNewest(1))
        let id = nextListener
        nextListener += 1
        listeners[id] = out
        out.onTermination = { _ in Task { await self.drop(id) } }
        out.yield(page)
        return stream
    }

    private func drop(_ id: Int) { listeners[id] = nil }
    private func tell() { let p = page; for l in listeners.values { l.yield(p) } }

    /// Loads the page from the start. What is there stays until its row has come again.
    @discardableResult
    public func load() async -> BrowsePage {
        state = .loading
        if specs.map(\.key) != made.map(\.key) { specs = made; rows = [:]; failures = [:] }
        tell()
        async let picture: Void = showHero(hero)
        await ask(specs)
        await picture
        if !specs.contains(where: { !$0.own && rows[$0.key] != nil }), !fallback.isEmpty, owed.isEmpty, !Task.isCancelled {
            let first = failures
            failures = [:]
            specs = fallback
            async let picture: Void = showHero(fallbackHero)
            await ask(fallback)
            await picture
            if rows.isEmpty, failures.isEmpty { failures = first }
        }
        await fill()
        if Task.isCancelled { return page }
        settle()
        return page
    }

    private func fill() async {
        guard rules.fill > 0 else { return }
        for _ in 0..<4 where !Task.isCancelled {
            let shown = Dictionary(page.rows.map { ($0.key, $0.items.count) }) { $1 }
            let short = specs.map(\.key).filter { rows[$0]?.hasMore == true && (shown[$0] ?? 0) < rules.fill }
            if short.isEmpty { return }
            await withTaskGroup(of: Void.self) { group in for k in short { group.addTask { await self.more(k) } } }
        }
    }

    /// Asks again for the rows that didn't come.
    @discardableResult
    public func retry() async -> BrowsePage {
        let missing = specs.filter { failures[$0.key] != nil }
        if missing.isEmpty { return page }
        state = .loading
        tell()
        await ask(missing)
        if !Task.isCancelled { settle() }
        return page
    }

    /// Asks again for one of them. False when it didn't come this time either.
    public func retry(_ key: String) async -> Bool {
        guard let spec = specs.first(where: { $0.key == key }), failures[key] != nil, busy.insert(key).inserted else { return true }
        await ask([spec])
        free(key, failures[key] == nil ? .came(0) : .failed)
        if !Task.isCancelled, state != .loading { settle() }
        return failures[key] == nil
    }

    private func settle() {
        state = !rows.isEmpty ? .ready : (failures.isEmpty && owed.isEmpty ? .empty : .failed(specs.lazy.compactMap { self.failures[$0.key] ?? self.owed[$0.key] }.first ?? .unreachable))
        tell()
    }

    private func showHero(_ from: @Sendable () async throws -> [Meta]) async {
        let list = (try? await from()) ?? []
        guard !Task.isCancelled, !list.isEmpty || !before.hero.isEmpty else { return }
        if list.isEmpty { heroOwed = true; standIn() } else { shownHero = list }
        tell()
    }

    private func ask(_ list: [RowSpec]) async {
        await withTaskGroup(of: (RowSpec, Result<[Meta], Error>).self) { group in
            for s in list {
                group.addTask { do { return (s, .success(try await s.fetch(1))) } catch { return (s, .failure(error)) } }
            }
            for await (s, answer) in group {
                if Task.isCancelled { continue }
                switch answer {
                case .success(let items):
                    failures[s.key] = nil; owed[s.key] = nil; stood.remove(s.key)
                    var seen = Set<String>()
                    let own = items.filter { seen.insert($0.id).inserted }
                    rows[s.key] = own.isEmpty ? nil : Loaded(items: Array(own.prefix(rules.most)), page: 1, hasMore: s.pages && items.count >= rules.fullPage && own.count < rules.most)
                case .failure(let e):
                    if before.rows[s.key] != nil { owed[s.key] = .of(e) } else { failures[s.key] = .of(e) }
                }
                standIn()
                tell()
            }
        }
    }

    /// The next page of a row, when its end comes into view. Asked twice at once, it is fetched
    /// once, and the second is told so, or waits for what comes of it (`joining`); one that fails can be asked again.
    @discardableResult
    public func more(_ key: String, joining: Bool = false) async -> More {
        guard let spec = specs.first(where: { $0.key == key }), let row = rows[key], row.hasMore else { return .end }
        guard busy.insert(key).inserted else { return joining ? await withCheckedContinuation { waiting[key, default: []].append($0) } : .busy }
        let answer = await next(spec, row)
        free(key, answer)
        return answer
    }

    private func free(_ key: String, _ answer: More) {
        busy.remove(key)
        for w in waiting.removeValue(forKey: key) ?? [] { w.resume(returning: answer) }
    }

    private func next(_ spec: RowSpec, _ row: Loaded) async -> More {
        let key = spec.key
        guard let got = try? await spec.fetch(row.page + 1) else { return Task.isCancelled ? .came(0) : .failed }
        guard !Task.isCancelled, var now = rows[key], now.page == row.page else { return .came(0) }
        func shown() -> Int { page.rows.first { $0.key == key }?.items.count ?? 0 }
        let had = shown()
        var ids = Set(now.items.map(\.id))
        now.items = Array((now.items + got.filter { ids.insert($0.id).inserted }).prefix(rules.most))
        now.page += 1
        now.hasMore = got.count >= rules.leastPage && now.items.count < rules.most && now.page < rules.mostPages
        rows[key] = now
        tell()
        return .came(max(0, shown() - had))
    }
}

/// The rows as the page shows them: repeats taken out by its rules, short ones left out.
func arrange(_ loaded: [(spec: RowSpec, items: [Meta], hasMore: Bool)], hero: [Meta], rules: RowRules) -> [BrowseRow] {
    func row(_ s: RowSpec, _ items: [Meta], _ more: Bool) -> BrowseRow {
        BrowseRow(key: s.key, title: s.title, kicker: s.kicker, addon: s.addon, items: items, ranked: s.ranked, hasMore: more)
    }
    var seen = Set(hero.map(\.id))
    var top: [BrowseRow] = []
    var rest = loaded
    if let name = rules.topTen, let t = loaded.first(where: { $0.spec.key == "trending" }), t.items.count >= 10 {
        let ten = Array(t.items.prefix(10))
        top = [BrowseRow(key: "top10", title: name, items: ten, ranked: true)]
        if case .once = rules.repeats { seen.formUnion(ten.map(\.id)) }
        rest.removeAll { $0.spec.key == "trending" }
    }
    var shown: [String: [Meta]] = [:]
    switch rules.repeats {
    case .any: for r in rest { shown[r.spec.key] = r.items }
    case .notHero: for r in rest { shown[r.spec.key] = r.spec.repeats ? r.items : r.items.filter { !seen.contains($0.id) } }
    case .once: for r in rest { shown[r.spec.key] = r.spec.repeats ? r.items : r.items.filter { seen.insert($0.id).inserted } }
    case .franchise:
        let held = Set(hero.map { Anime.franchiseKey($0.name) })
        var pools: [String: Set<String>] = [:]
        for r in rest {
            shown[r.spec.key] = r.spec.repeats ? r.items : r.items.compactMap { m in
                guard pools[r.spec.pool, default: held].insert(Anime.franchiseKey(m.name)).inserted else { return nil }
                var m = m
                m.name = Anime.franchiseName(m.name)
                return m
            }
        }
    case .topUp(let least, let first):
        let guarded = seen
        for r in first.compactMap({ k in rest.first { $0.spec.key == k || $0.spec.key.startsWith(k + ":") } }) + rest where shown[r.spec.key] == nil {
            if r.spec.repeats { shown[r.spec.key] = r.items; continue }
            var taken = r.items.filter { seen.insert($0.id).inserted }
            var ids = Set(taken.map(\.id))
            // First from what other rows show, and only then from the big picture.
            for hold in [guarded, []] where taken.count < least {
                for m in r.items where taken.count < least && !hold.contains(m.id) && ids.insert(m.id).inserted { taken.append(m) }
            }
            shown[r.spec.key] = taken
        }
    }
    return top + rest.compactMap { r in
        let items = shown[r.spec.key] ?? []
        return items.isEmpty || (!r.spec.own && items.count < rules.least) ? nil : row(r.spec, items, r.hasMore)
    }
}
