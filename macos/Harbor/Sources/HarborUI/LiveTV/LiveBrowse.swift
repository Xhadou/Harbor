import HarborKit
import Observation

/// Which channels a view of Live TV shows: a group, a search, as a grid or a guide. The page has
/// one, and so has the guide over the picture.
@MainActor
@Observable
final class LiveBrowse {
    enum Mode: String { case home, grid, guide, multiview }
    enum Pick: Hashable { case all, favorites, group(String) }

    @ObservationIgnored private unowned let live: LiveModel
    @ObservationIgnored private let saves: String

    var mode: Mode {
        didSet {
            guard mode != oldValue else { return }
            live.shelf.choose(saves, mode.rawValue)
            if mode == .home { query = "" }
            find()
        }
    }
    var pick: Pick { didSet { if pick != oldValue { find() } } }
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            if mode == .home, !query.isEmpty { mode = .grid }
            // The field offers every channel, and the page may have opened on the favorites.
            if oldValue.isEmpty, pick == .favorites { pick = .all } else { find() }
        }
    }
    private(set) var shown: [LiveChannel] = []

    init(_ live: LiveModel, saves: String, mode: Mode) {
        self.live = live; self.saves = saves; self.mode = mode
        pick = live.favorites.isEmpty ? .all : .favorites
    }

    func reset() {
        pick = live.favorites.isEmpty ? .all : .favorites
        query = ""
    }

    /// The way back within the page: to its first view.
    var canGoBack: Bool { mode != .home || !query.isEmpty }
    func goBack() {
        reset()
        mode = .home
    }

    func leaveHidden() { if case .group(let g) = pick, live.prefs.hidden.contains(g) { pick = .all } }

    /// The channels for the group and what is typed: fast enough to do on every letter.
    func find() {
        if pick == .favorites { shown = favorites(); return }
        guard let lineup = live.lineup else { shown = []; return }
        let group: String? = if case .group(let g) = pick { g } else { nil }
        let found = lineup.find(group: group, query: query)
        // The guide starts with the networks everybody knows, as the grid does with its rows of them.
        let plain = mode == .guide && group == nil && query.trimmingCharacters(in: .whitespaces).isEmpty
        shown = plain && !live.topRows.isEmpty ? TopNetworks.promoted(found, live.topRows.map(\.row), among: live.inRegion) : found
    }

    /// Those of every playlist, each under its playlist's name.
    private func favorites() -> [LiveChannel] {
        let names = Dictionary(live.sources.map { ($0.id, $0.name) }) { a, _ in a }
        let all = live.favorites.filter { !$0.url.isEmpty }.map { k in
            var ch = live.home?.channel(k.id) ?? k.channel
            ch.group = names[k.sourceId] ?? tr("Favorites")
            return ch
        }.sorted { a, b in
            let x = (a.group ?? "").localizedStandardCompare(b.group ?? "")
            return x == .orderedSame ? a.name.localizedStandardCompare(b.name) == .orderedAscending : x == .orderedAscending
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? all : all.filter { ArabicText.matches("\($0.name) \($0.group ?? "")", q) }
    }
}
