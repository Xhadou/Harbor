import HarborKit
import SwiftUI

/// How a video's sources are laid out: the plain List, the Table, or one Card with the rest folded under it.
enum PickerLayout { case list, table, card }

extension AppModel {
    var sourceSort: SourceSort { setting("sourceSort")?.string.flatMap(SourceSort.init) ?? .default }

    /// What is listed of what was found. A download has to be a file, and a child isn't sent out of Harbor to a page.
    func offered(_ found: FoundSources, _ r: SourcesRequest) -> [ScoredStream] { r.download || active?.kid == true ? found.playable : found.all }

    /// The page a source only is, elsewhere. A child's profile opens none.
    func page(of s: TableSource) -> URL? {
        guard active?.kid != true, s.opensPage, let url = s.source.parsed.stream.externalUrl.flatMap(URL.init), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}

/// The Table as it stands: how it is sorted and filtered, and the rows as they are drawn. While the pointer or
/// the keys are on them no row moves, comes or goes; what the viewer asks for applies at once.
@MainActor @Observable
final class PickerState {
    enum Order { case harbor, addon, together }

    private(set) var all: [TableSource] = []
    private(set) var rows: [TableSource] = []
    private(set) var pick: TableSource?
    private(set) var reasons: [PickReason] = []
    private(set) var groups: (main: [SourceTable.Group], more: [SourceTable.Group]) = ([], [])
    /// The held rows are no longer what the list would show.
    private(set) var changed = false
    private(set) var matching = 0
    private(set) var ready = 0
    private(set) var mostSeeders = 0.0
    private(set) var noneCached = false
    /// The order the drawn rows stand in, which waits with them.
    private(set) var shownSort: TableSort?
    private(set) var last: String?
    var filters: SourceTable.Filters = [:]
    /// Unfolded, where they lie over the list.
    var filtersOpen = false
    var cachedOnly = false
    var moreOpen = false
    var everyRow = false
    var sort: TableSort?
    /// A party's order stands until a heading is used.
    var sorted = false
    private(set) var order = Order.harbor

    /// Condensed: the best source of each quality, the quality that was asked for, and the folded list.
    private(set) var steps: [SourceTable.Step] = []
    var tier: Tier?
    var drawerOpen = false
    var drawerAddon: String?

    /// The List: its menus, and the addons in the order they are installed. `drawerAddon` is the one it shows.
    private(set) var menus: [SourceTable.Menu] = []
    private(set) var addons: [SourceTable.AddonCount] = []

    /// The addons' logos, by id.
    @ObservationIgnored private(set) var logos: [String: String] = [:]
    /// The pointer is on the rows.
    var holding = false
    /// Whether the viewer is among the rows, which stay where they are meanwhile.
    var inUse: Bool { !rows.isEmpty && (holding || (keys.stepped && keys.lit?.hasPrefix("row:") == true)) }
    @ObservationIgnored private var addonOrder = true
    @ObservationIgnored let keys = SpotKeys()

    func logo(of a: SourceTable.AddonCount) -> String? { all.first { $0.addonKey == a.key }.flatMap { logos[$0.source.parsed.stream.addonId] } }

    var usedSort: TableSort? { order == .together && !sorted ? nil : sort }
    var canCachedOnly: Bool { all.contains(where: \.startsAtOnce) }

    /// `asked`: by the viewer, so held rows give way.
    func refresh(_ desk: SourceDesk, request: SourcesRequest, model: AppModel, asked: Bool) {
        let host = request.download ? nil : model.extras.party.hostSource(for: request.title, video: request.videoId, roomId: request.roomId)
        if logos.isEmpty { logos = Dictionary((model.browse?.descriptors ?? []).compactMap { d in AddonManager.logo(d).flatMap { l in d["manifest"]?["id"]?.text.map { ($0, l) } } }) { a, _ in a } }
        let anime = ["kitsu:", "mal:", "anilist:", "anidb:", "simkl:"].contains(where: request.title.id.hasPrefix)
        let layout = model.pickerLayout(request), found = model.offered(desk.found, request)
        let list = host?.nearest(found) ?? found
        order = host != nil ? .together : model.setting("streamSort")?.string ?? "addon" == "addon" || !StreamChoices(settings: model.settings).priority.isEmpty ? .addon : .harbor
        if layout == .list { return refreshList(list, isEpisode: !request.title.isMovie, isAnime: anime, known: desk.found.readings, request, model, asked: asked) }
        all = SourceTable.read(list, isEpisode: !request.title.isMovie, isAnime: anime, marksDub: model.flag("showDubBadge"), known: desk.found.readings)

        let ready = cachedOnly ? all.filter(\.startsAtOnce) : all
        noneCached = cachedOnly && ready.isEmpty && !all.isEmpty
        let pool = ready.isEmpty ? all : ready
        let fits = SourceTable.filter(pool, filters, noneCached: noneCached)
        let newest = SourceTable.sort(fits, usedSort)
        matching = fits.count
        self.ready = fits.count(where: \.startsAtOnce)
        groups = SourceTable.groups(pool, filters, noneCached: noneCached)
        if groups.more.contains(where: { filters[$0.key] != nil }) { moreOpen = true }

        let held = SourcePick.hold(rows, newest, holding: holding && !asked && !rows.isEmpty) { $0.id }
        rows = held.rows
        changed = held.changed
        if !changed { shownSort = usedSort }
        mostSeeders = rows.compactMap(\.seeders).max() ?? 0
        let carry = model.playedLast(all.map(\.source), request)
        last = carry.flatMap { c in rows.first { $0.source == c }?.id }
        if changed, let now = pick, rows.contains(where: { $0.id == now.id }) { return }

        // Harbor's own order, whatever the list is sorted by: what starts at once first.
        let shown = rows.map(\.source), once = pool.filter(\.startsAtOnce).map(\.source)
        let ranked = (host == nil ? once : []) + pool.map(\.source)
        let failed = Set(shown.filter { model.failedSources.has($0.parsed.stream) })
        let preferred = host != nil ? host.flatMap { h in ranked.first.flatMap { h.closeness($0.parsed) != nil ? $0 : nil } } : carry ?? desk.found.primary
        steps = SourceTable.steps(pool)
        if let key = drawerAddon, !rows.contains(where: { $0.addonKey == key }) { drawerAddon = nil }
        let best = tier.flatMap { t in steps.first { $0.tier == t }?.source.source } ?? SourcePick.pick(shown, preferred: preferred, ranked: ranked, failed: failed)
        pick = best.flatMap { b in rows.first { $0.source == b } }
        reasons = pick.map { p in
            let wanted = request.title.isMovie ? nil : model.asked(request).episode.map { WantedEpisode(season: model.asked(request).season, episode: $0, anySeason: anime) }
            return SourcePick.reasons(p.source, in: shown, episode: wanted, playedLast: p.id == last, debrids: model.pickDebrids,
                                      streamsPeers: TorrentRules(settings: model.settings).allows(p.source.parsed))
        } ?? []
    }
}

extension PickerState {
    /// The List's rows, menus and addons (stremio-layout.tsx). What comes while the pointer or the keys are on a
    /// row goes under the others, and to its own place once they have left.
    private func refreshList(_ list: [ScoredStream], isEpisode: Bool, isAnime: Bool, known: [Int: SourceReading], _ request: SourcesRequest, _ model: AppModel, asked: Bool) {
        all = SourceTable.readList(list, isEpisode: isEpisode, isAnime: isAnime, marksDub: model.flag("showDubBadge"), known: known)
        if let a = drawerAddon, !all.isEmpty, !all.contains(where: { $0.addonKey == a }) { drawerAddon = nil }
        let rank = Dictionary(model.addons.enumerated().map { ($0.element.base, $0.offset) }) { a, _ in a }
        let here = drawerAddon.map { a in all.filter { $0.addonKey == a } } ?? all
        filters = SourceTable.holding(filters, here)
        menus = SourceTable.menus(here, filters)
        addons = SourceTable.addons(all, rank: rank)
        let newest = SourceTable.listed(all, filters, by: model.sourceSort, addon: drawerAddon, ranked: order != .harbor, rank: rank)
        let kept = SourcePick.growing(rows, newest, holding: inUse && !asked) { $0.id }
        rows = kept.rows
        changed = kept.changed
        last = request.download ? nil : model.playedLast(all.map(\.source), request).flatMap { c in rows.first { $0.source == c }?.id }
        if !keys.used { keys.set(rows.first.map { "row:\($0.id)" }) }
    }

    /// A menu, an addon or a saved filter narrows the List, or it is sorted another way.
    func narrowed(_ model: AppModel) -> Bool { !filters.isEmpty || CustomStreamFilters.active(model.settings) != nil || model.sourceSort != .default }
}

/// What a press on a source does (pick-action-button.tsx).
enum PickAction: Equatable {
    case play, page
    /// A service has to fetch it first.
    case cache(String)
    case queued(String)
    /// Nothing here can play it.
    case none

    var symbol: String {
        switch self {
        case .play: "play.fill"
        case .page: "arrow.up.forward.square"
        case .cache: "arrow.down.to.line"
        case .queued: "checkmark"
        case .none: "bolt.slash"
        }
    }

    @MainActor static func of(_ s: TableSource, _ model: AppModel) -> PickAction {
        let p = s.source.parsed
        if s.opensPage { return .page }
        guard p.playsFromPeers else { return .play }
        if let service = model.pickDebrids.first(where: \.queues) { return model.extras.debrids.isQueued(p) ? .queued(service.name) : .cache(service.name) }
        return TorrentRules(settings: model.settings).allows(p) ? .play : .none
    }
}

/// The words of the Table (modern-pick.tsx, modern-filters.tsx, modern-order.tsx).
@MainActor enum PickerWords {
    static func group(_ d: SourceTable.Dim) -> String {
        switch d {
        case .release: tr("Release")
        case .dub: tr("Audio")
        case .resolution: tr("Resolution")
        case .hdr: tr("HDR")
        case .source: tr("Source")
        case .addon: tr("Addon")
        case .codec: tr("Video codec")
        case .audio: tr("Audio codec")
        case .availability: tr("Availability")
        }
    }

    static func choice(_ d: SourceTable.Dim, _ v: String, names: [String: String]) -> String {
        if d == .addon { return names[v].flatMap { $0.isEmpty ? nil : $0 } ?? tr("Source") }
        return switch v {
        case "single": tr("Single episode")
        case "batch": tr("Batch")
        case "sub": tr("Subbed")
        case "dub": tr("Dubbed")
        case "dual": tr("Dual")
        case "Remux": tr("Remux")
        case "BluRay": "Blu-ray"
        case "Cached": tr("Cached")
        case "Debrid": tr("Debrid")
        default: v
        }
    }

    static func order(_ o: PickerState.Order) -> String {
        switch o {
        case .harbor: tr("In Harbor ranking order.")
        case .addon: tr("In addon order.")
        case .together: tr("In Watch Together order, the host's source first.")
        }
    }

    static func back(_ o: PickerState.Order) -> String {
        switch o {
        case .harbor: tr("Back to Harbor ranking")
        case .addon: tr("Back to addon order")
        case .together: tr("Back to Watch Together order")
        }
    }

    static func sorted(_ s: TableSort) -> String {
        switch (s.key, s.dir) {
        case (.name, .asc): tr("Sorted by release, A to Z.")
        case (.name, .desc): tr("Sorted by release, Z to A.")
        case (.resolution, .asc): tr("Sorted by resolution, lowest first.")
        case (.resolution, .desc): tr("Sorted by resolution, highest first.")
        case (.seeders, .asc): tr("Sorted by seeders, fewest first.")
        case (.seeders, .desc): tr("Sorted by seeders, most first.")
        case (.size, .asc): tr("Sorted by size, smallest first.")
        case (.size, .desc): tr("Sorted by size, largest first.")
        }
    }

    static func reason(_ r: PickReason) -> String {
        switch r {
        case .playedLast: tr("Played last time.")
        case .library(let p): tr("In your {providers} library.", ["providers": p.joined(separator: " + ")])
        case .cached(let p): tr("Cached on {providers}, so it starts at once.", ["providers": p.joined(separator: " + ")])
        case .addonCached: tr("Cached, so it starts at once.")
        case .notCached(let p?): tr("Not cached yet, so {provider} has to fetch it first.", ["provider": p])
        case .notCached(nil): tr("Not cached yet.")
        case .peers: tr("Streams from peers.")
        case .mostSeeders(let r): tr("Most seeders at {resolution}.", ["resolution": r.rawValue])
        case .exactEpisode: tr("Exactly this episode.")
        case .batch: tr("A batch.")
        case .hdr(let f): f.count > 1 ? tr("With {first} and {second}.", ["first": f[0], "second": f[1]]) : tr("With {format}.", ["format": f[0]])
        }
    }

    /// The pick in a sentence, its name and resolution standing out wherever a language puts them.
    static func pick(_ s: TableSource, filtered: Bool) -> AttributedString {
        func strong(_ t: String) -> String { "\u{2068}\(t)\u{2069}" }
        let resolution = strong(s.resolution?.rawValue ?? tr("unknown quality"))
        let size = SourceDescription.formatSize(s.size)?.replacing(" ", with: "\u{a0}") ?? tr("size unknown")
        let text: String
        if s.title.kind == .group {
            let v: Words.Vars = ["name": strong(s.title.text), "resolution": resolution, "size": size]
            text = filtered ? tr("With these filters, Harbor's pick is {name} in {resolution}, {size}.", v) : tr("Harbor's pick is {name} in {resolution}, {size}.", v)
        } else {
            let v: Words.Vars = ["addon": strong(s.addonName.isEmpty ? tr("Source") : s.addonName), "resolution": resolution, "size": size]
            text = filtered ? tr("With these filters, Harbor's pick comes from {addon}, in {resolution}, {size}.", v) : tr("Harbor's pick comes from {addon}, in {resolution}, {size}.", v)
        }
        var out = AttributedString(), on = false
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\u{2068}" || $0 == "\u{2069}" }) {
            var piece = AttributedString(String(part))
            piece.foregroundColor = on ? Theme.ink : Theme.inkMuted
            if on { piece.font = .system(size: 20, weight: .semibold) }
            out += piece
            on.toggle()
        }
        return out
    }

    static func failure(_ f: AddonAnswer.Failure) -> String {
        switch f {
        case .timedOut: tr("timed out")
        case .refused: tr("returned an error")
        case .unreachable: tr("couldn't be reached")
        }
    }

    static func leftOut(_ label: String) -> String {
        _ = [trKey("sketchy files"), trKey("cam rips"), trKey("tiny stubs"), trKey("oversized"), trKey("year mismatch"), trKey("wrong episode"), trKey("season packs"),
             trKey("scam metadata"), trKey("dead torrents"), trKey("language"), trKey("trailers/extras"), trKey("stub files"), trKey("wrong movie")]
        return tr(label)
    }
}
