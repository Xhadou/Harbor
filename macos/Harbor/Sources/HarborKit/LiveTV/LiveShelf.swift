import Foundation

/// A channel somebody keeps, or watched: enough to play it while its playlist isn't loaded.
public struct KeptChannel: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var logo: String?
    public var group: String?
    public var url: String
    public var tvgId: String?
    public var sourceId: String
    /// How often it was played, and when last; nil for a favourite.
    public var count: Int?
    public var lastAt: Int?

    public init(_ ch: LiveChannel) {
        id = ch.id; name = ch.name; logo = ch.logo; group = ch.group; url = ch.url; tvgId = ch.tvgId; sourceId = ch.sourceId
    }

    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.string else { return nil }
        self.id = id
        name = o["name"]?.string ?? ""; logo = o["logo"]?.string; group = o["group"]?.string; url = o["url"]?.string ?? ""; tvgId = o["tvgId"]?.string
        sourceId = o["sourceId"]?.string ?? LiveChannel.sourceId(of: id)
        count = o["count"]?.int; lastAt = o["lastAt"]?.int
    }

    var json: JSON {
        var o: JSON.Object = JSON.Object([("id", .string(id)), ("name", .string(name)), ("logo", JSON(logo)), ("group", JSON(group)), ("url", .string(url))])
        if count == nil { o["tvgId"] = JSON(tvgId) }
        o["sourceId"] = .string(sourceId)
        if let count { o["count"] = JSON(count); o["lastAt"] = JSON(lastAt ?? 0) }
        return .object(o)
    }

    public var channel: LiveChannel { LiveChannel(id: id, tvgId: tvgId, name: name, logo: logo, group: group, url: url) }
}

/// What a profile keeps about its channels on this Mac: favourites, pins, order, what was watched, guide
/// channels picked by hand (favorites.tsx, pins.ts, group-order.ts, channel-stats.ts, epg-map.ts,
/// country-prefs.ts, in their formats). None of it is in the account, there as here.
public struct LiveShelf: Sendable {
    private let store: Store
    private let profile: String

    /// `store` is a sealed one: what is kept holds the channels' addresses.
    public init(store: Store, profile: String) { self.store = store; self.profile = profile }

    public static let maxStats = 600
    private static let favoritesKey = "harbor.iptv.favorites.v2", pinsKey = "harbor.iptv.pins.v1", groupsKey = "harbor.iptv.groupPrefs.v1"
    private static let statsKey = "harbor.iptv.stats.v1", guideKey = "harbor.iptv.epgmap.v1", countriesKey = "harbor.iptv.countryPrefs.v1"

    private func json(_ k: String) -> JSON? { store.string("\(k).\(profile)").flatMap { try? JSON(parsing: $0) } }
    private func put(_ k: String, _ j: JSON) { store.set(j.serialized, for: "\(k).\(profile)") }

    /// A small choice of the page: the playlist shown, the way it is shown.
    public func choice(_ name: String) -> String? { store.string("harbor.iptv.\(name).\(profile)") }
    public func choose(_ name: String, _ v: String?) {
        if let v { store.set(v, for: "harbor.iptv.\(name).\(profile)") } else { store.remove("harbor.iptv.\(name).\(profile)") }
    }

    // MARK: Favourites and pins

    public var favorites: [KeptChannel] { (json(Self.favoritesKey)?.array ?? []).compactMap(KeptChannel.init) }
    public func save(favorites: [KeptChannel]) { put(Self.favoritesKey, .array(favorites.map(\.json))) }

    public var pins: [String] { (json(Self.pinsKey)?.array ?? []).compactMap(\.string) }
    public func save(pins: [String]) { put(Self.pinsKey, .array(pins.map { .string($0) })) }

    // MARK: Groups, countries

    private func list(_ j: JSON?) -> [String] { (j?.array ?? []).compactMap(\.string) }

    public func groups(_ source: String) -> GroupPrefs {
        let p = json(Self.groupsKey)?[source]
        return GroupPrefs(pinned: list(p?["pinned"]), hidden: list(p?["hidden"]))
    }
    public func save(groups p: GroupPrefs, _ source: String) {
        edit(Self.groupsKey) { $0[source] = ["pinned": .array(p.pinned.map { .string($0) }), "hidden": .array(p.hidden.map { .string($0) })] }
    }

    public func countries(_ source: String) -> [String] { list(json(Self.countriesKey)?[source]?["selected"]) }
    public func save(countries: [String], _ source: String) { edit(Self.countriesKey) { $0[source] = ["selected": .array(countries.map { .string($0) })] } }

    // MARK: Guide channels picked by hand

    public var overrides: [String: String] {
        Dictionary((json(Self.guideKey)?.object ?? JSON.Object()).compactMap { k, v in v.string.map { (k, $0) } }) { $1 }
    }
    public func override(_ channel: String, with guide: String?) { edit(Self.guideKey) { $0[channel] = guide.map { .string($0) } } }

    // MARK: Watched

    public var stats: [String: KeptChannel] {
        Dictionary((json(Self.statsKey)?.object ?? JSON.Object()).compactMap { k, v in KeptChannel(v).map { (k, $0) } }) { $1 }
    }

    public func played(_ ch: LiveChannel, now: Int) {
        if ch.url.isEmpty { return }
        var all = stats
        var s = KeptChannel(ch)
        s.count = (all[ch.id]?.count ?? 0) + 1
        s.lastAt = now
        all[ch.id] = s
        let kept = all.count > Self.maxStats ? Array(Self.recent(all).prefix(Self.maxStats)) : Array(all.values)
        put(Self.statsKey, .object(JSON.Object(kept.sorted { $0.id < $1.id }.map { ($0.id, $0.json) })))
    }

    /// The last watched first.
    public static func recent(_ all: [String: KeptChannel], source: String? = nil) -> [KeptChannel] {
        usable(all, source).sorted { ($0.lastAt ?? 0, $1.id) > ($1.lastAt ?? 0, $0.id) }
    }
    /// The most watched first.
    public static func top(_ all: [String: KeptChannel], source: String? = nil) -> [KeptChannel] {
        usable(all, source).sorted { ($0.count ?? 0, $0.lastAt ?? 0, $1.id) > ($1.count ?? 0, $1.lastAt ?? 0, $0.id) }
    }
    private static func usable(_ all: [String: KeptChannel], _ source: String?) -> [KeptChannel] {
        all.values.filter { !$0.url.isEmpty && (source == nil || $0.sourceId == source) }
    }

    // MARK: Leaving

    private func edit(_ k: String, _ change: (inout JSON.Object) -> Void) {
        var o = json(k)?.object ?? JSON.Object()
        change(&o)
        put(k, .object(o))
    }

    /// A playlist that was removed takes everything kept about it along (source-cleanup.ts).
    public func forget(source: String) {
        let mark = "\(source)::"
        func mine(_ k: KeptChannel) -> Bool { k.sourceId == source || k.id.hasPrefix(mark) }
        save(favorites: favorites.filter { !mine($0) })
        save(pins: pins.filter { !$0.hasPrefix(mark) })
        edit(Self.groupsKey) { $0[source] = nil }
        edit(Self.countriesKey) { $0[source] = nil }
        edit(Self.guideKey) { o in for k in o.keys where k.hasPrefix(mark) { o[k] = nil } }
        edit(Self.statsKey) { o in for (k, v) in o where KeptChannel(v).map(mine) ?? true { o[k] = nil } }
    }

    /// A profile that is gone.
    public static func forget(profile: String, in store: Store) {
        for k in store.keys where k.hasPrefix("harbor.iptv.") && k.hasSuffix(".\(profile)") { store.remove(k) }
    }
}
