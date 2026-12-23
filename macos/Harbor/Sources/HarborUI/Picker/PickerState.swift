import HarborKit
import SwiftUI

extension AppModel {
    /// The Table in place of the plain list; saving to this Mac keeps the list.
    func showsTable(_ r: SourcesRequest) -> Bool { !r.download && setting("pickerLayout")?.string == "modern" }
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
    /// The hashes TorBox was told to fetch, and the one it is being told of.
    var queued: Set<String> = []
    var sending: String?

    /// The addons' logos, by id.
    @ObservationIgnored private(set) var logos: [String: String] = [:]
    @ObservationIgnored var holding = false
    @ObservationIgnored private var addonOrder = true
    @ObservationIgnored let keys = SpotKeys()

    var usedSort: TableSort? { order == .together && !sorted ? nil : sort }
    var canCachedOnly: Bool { all.contains(where: \.startsAtOnce) }

    /// `asked`: by the viewer, so held rows give way.
    func refresh(_ desk: SourceDesk, request: SourcesRequest, model: AppModel, asked: Bool) {
        let host = model.extras.party.hostSource(for: request.title, video: request.videoId, roomId: request.roomId)
        if logos.isEmpty { logos = Dictionary((model.browse?.descriptors ?? []).compactMap { d in AddonManager.logo(d).flatMap { l in d["manifest"]?["id"]?.text.map { ($0, l) } } }) { a, _ in a } }
        let anime = ["kitsu:", "mal:", "anilist:", "anidb:", "simkl:"].contains(where: request.title.id.hasPrefix)
        let list = host?.nearest(desk.found.all) ?? desk.found.all
        order = host != nil ? .together : model.setting("streamSort")?.string ?? "addon" == "addon" || !StreamChoices(settings: model.settings).priority.isEmpty ? .addon : .harbor
        all = SourceTable.read(list, isEpisode: !request.title.isMovie, isAnime: anime, marksDub: model.flag("showDubBadge"))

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
        let carry = model.carryOn(all.map(\.source), last: model.lastSource(request.title))
        last = carry.flatMap { c in rows.first { $0.source == c }?.id }
        if changed, let now = pick, rows.contains(where: { $0.id == now.id }) { return }

        // Harbor's own order, whatever the list is sorted by: what starts at once first.
        let shown = rows.map(\.source), once = pool.filter(\.startsAtOnce).map(\.source)
        let ranked = (host == nil ? once : []) + pool.map(\.source)
        let failed = Set(shown.filter { model.failedSources.has($0.parsed.stream) })
        let preferred = host != nil ? host.flatMap { h in ranked.first.flatMap { h.closeness($0.parsed) != nil ? $0 : nil } } : carry ?? desk.found.primary
        let best = SourcePick.pick(shown, preferred: preferred, ranked: ranked, failed: failed)
        pick = best.flatMap { b in rows.first { $0.source == b } }
        reasons = pick.map { p in
            let wanted = request.title.isMovie ? nil : model.asked(request).episode.map { WantedEpisode(season: model.asked(request).season, episode: $0, anySeason: anime) }
            return SourcePick.reasons(p.source, in: shown, episode: wanted, playedLast: p.id == last, debrids: model.pickDebrids,
                                      streamsPeers: TorrentRules(settings: model.settings).allows(p.source.parsed))
        } ?? []
    }
}

/// What a press on a source does (pick-action-button.tsx).
enum PickAction: Equatable {
    case play, page
    /// TorBox has to fetch it first.
    case cache(String)
    case queued(String)
    /// Nothing here can play it.
    case none

    @MainActor static func of(_ s: TableSource, _ state: PickerState, _ model: AppModel) -> PickAction {
        let p = s.source.parsed
        if s.opensPage { return .page }
        guard p.playsFromPeers else { return .play }
        if let hash = p.stream.infoHash?.lowercased(), state.queued.contains(hash) { return .queued("TorBox") }
        if let service = model.pickDebrids.first(where: \.queues) { return .cache(service.name) }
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

    static func debrid(_ f: TorBoxDebrid.Failure) -> String {
        switch f {
        case .unauthorized: tr("{name} rejected your API key.", ["name": "TorBox"])
        case .notPremium: tr("Your {name} subscription looks expired.", ["name": "TorBox"])
        case .rateLimited: tr("{name} is rate-limiting Harbor right now.", ["name": "TorBox"])
        case .other(let code): tr("{name} returned an error ({code}).", ["name": "TorBox", "code": code])
        default: tr("{name} is temporarily unavailable (server error).", ["name": "TorBox"])
        }
    }

    static func leftOut(_ label: String) -> String {
        _ = [trKey("sketchy files"), trKey("cam rips"), trKey("tiny stubs"), trKey("oversized"), trKey("year mismatch"), trKey("wrong episode"), trKey("season packs"),
             trKey("scam metadata"), trKey("dead torrents"), trKey("language"), trKey("trailers/extras"), trKey("stub files"), trKey("wrong movie")]
        return tr(label)
    }
}
