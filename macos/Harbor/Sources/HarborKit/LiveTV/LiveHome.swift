import Foundation

public struct ChannelRail: Sendable, Identifiable {
    public var id: String
    public var title: String
    /// The group it is a part of, to go on to.
    public var group: String?
    public var country: String?
    public var channels: [LiveChannel]
}

/// What the first page of Live TV shows of a playlist (views/live/live-home/use-live-home.ts). Sorting
/// tens of thousands of channels into it is done once a playlist, off the main thread.
public struct LiveHome: Sendable {
    private static let junk = JSRegex(#"\b(xxx|adult|adults|porn|ppv|vip|sex|hardcore|nsfw)\b|18\s*\+|\+\s*18|^[\s#*\-=._|~>]+$"#, "i")
    private static let maxRails = 120, themeCap = 60, railCap = 30
    private static let themes: [(key: String, title: String, re: JSRegex)] = [
        ("sports", trKey("Sports"), #"\b(sports?|espn|bein|sky\s?sport|nfl|nba|mlb|nhl|ufc|wwe|boxing|football|soccer|dazn|fubo|golf|tennis|nascar|motogp|formula)\b"#),
        ("news", trKey("News"), #"\b(news|cnn|bbc|msnbc|cnbc|bloomberg|newsmax|gb\s?news|al\s?jazeera|sky\s?news|fox\s?news)\b"#),
        ("movies", trKey("Movies"), #"\b(movies?|cinema|film|films|hbo|cinemax|starz|showtime|tcm|mgm|paramount)\b"#),
        ("kids", trKey("Kids & Family"), #"\b(kids?|cartoon|disney|nick|nickelodeon|junior|baby|boomerang|cbeebies|pbs\s?kids)\b"#),
        ("entertainment", trKey("Entertainment"), #"\b(entertain\w*|comedy|drama|lifestyle|reality|bravo|tlc|usa\s?network|tnt|fx|amc)\b"#),
        ("docs", trKey("Documentary"), #"\b(document\w*|discovery|history|nat\s?geo|national\s?geographic|science|animal|smithsonian)\b"#),
        ("music", trKey("Music"), #"\b(music|mtv|vevo|vh1|kerrang|stingray|trace|hits)\b"#),
    ].map { ($0.0, $0.1, JSRegex($0.2, "i")) }

    private let byId: [String: Int]
    private let byGroup: [String: [Int]]
    private let themed: [[Int]]
    private let topGroups: [String]
    private let byCountry: [String: [LiveChannel]]
    public let channels: [LiveChannel]
    public let countries: [(country: ChannelCountry, count: Int)]

    public init(_ channels: [LiveChannel]) {
        self.channels = channels
        var ids: [String: Int] = [:], groups: [String: [Int]] = [:], order: [String] = []
        var themed = [[Int]](repeating: [], count: Self.themes.count)
        var groupThemes: [String: [Bool]] = [:]
        for (i, ch) in channels.enumerated() {
            ids[ch.id] = i
            let g = ch.groupName
            if groups[g] == nil {
                order.append(g)
                let h = JSHaystack(g)
                groupThemes[g] = Self.themes.map { $0.re.test(h) }
            }
            groups[g, default: []].append(i)
            var name: JSHaystack?
            for t in Self.themes.indices where themed[t].count < Self.themeCap {
                if !groupThemes[g]![t] {
                    let h = name ?? JSHaystack(ch.name)
                    name = h
                    if !Self.themes[t].re.test(h) { continue }
                }
                themed[t].append(i)
            }
        }
        byId = ids; byGroup = groups; self.themed = themed
        topGroups = order.filter { groups[$0]!.count >= 4 && !Self.junk.test($0) }.stableSorted { groups[$0]!.count > groups[$1]!.count }
        let c = ChannelCountry.index(channels)
        byCountry = c.channels
        countries = c.countries.filter { $0.count >= 4 }
    }

    public func channel(_ id: String) -> LiveChannel? { byId[id].map { channels[$0] } }
    private func current(_ k: KeptChannel) -> LiveChannel { channel(k.id) ?? k.channel }

    /// What the profile is likely to want, ahead of the playlist's own order.
    public struct Mine: Sendable {
        public var recent: [LiveChannel] = []
        public var top: [LiveChannel] = []
        public var favorites: [LiveChannel] = []
        public init() {}
    }

    public func mine(source: String, stats: [String: KeptChannel], favorites: [KeptChannel]) -> Mine {
        var m = Mine()
        m.recent = LiveShelf.recent(stats, source: source).prefix(20).map(current)
        m.top = LiveShelf.top(stats, source: source).prefix(20).map(current)
        m.favorites = favorites.filter { $0.sourceId == source || byId[$0.id] != nil }.map(current).filter { !$0.url.isEmpty }
        return m
    }

    /// The first six to put forward: watched and kept ones with something on, else the playlist's first.
    public func spotlight(_ mine: Mine, guide: GuideMatch?, now: Int) -> [LiveChannel] {
        let pool = Self.unique(mine.favorites + mine.top + mine.recent)
        if pool.isEmpty { return Array(channels.prefix(6)) }
        func score(_ ch: LiveChannel) -> Int {
            let on = guide?.now(ch, now).current
            return (on == nil ? 0 : 4) + (on?.icon == nil ? 0 : 2) + (ch.logo.given == nil ? 0 : 1)
        }
        return Array(pool.map { ($0, score($0)) }.stableSorted { $0.1 > $1.1 }.prefix(6).map(\.0))
    }

    /// Up to sixteen channels the guide knows something is on.
    public func onNow(_ mine: Mine, guide: GuideMatch, now: Int) -> [LiveChannel] {
        var out: [LiveChannel] = []
        let first = Self.unique(mine.recent + mine.favorites + mine.top)
        let seen = Set(first.map(\.id))
        for ch in first where GuideMatch.at(guide.slots(ch), now).current != nil { out.append(ch) }
        for ch in channels.prefix(600) {
            if out.count >= 16 { break }
            if !seen.contains(ch.id), GuideMatch.at(guide.slots(ch), now).current != nil { out.append(ch) }
        }
        return out
    }

    private static func unique(_ all: [LiveChannel]) -> [LiveChannel] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    private func rail(_ g: String, _ list: some Sequence<LiveChannel>, country: String? = nil) -> ChannelRail {
        ChannelRail(id: country.map { "co:\($0):\(g)" } ?? "cat:\(g)", title: ChannelCountry.strippingPrefix(g), group: g,
                    country: country ?? ChannelCountry.of(group: g)?.code, channels: Array(list.prefix(Self.railCap)))
    }

    /// The viewer's own rows, then the playlist by country, or by theme and size.
    public func rails(_ mine: Mine, pinned: [String], countries selected: [String]) -> [ChannelRail] {
        var out: [ChannelRail] = []
        if !mine.recent.isEmpty { out.append(ChannelRail(id: "recent", title: trKey("Continue watching"), channels: mine.recent)) }
        if !mine.favorites.isEmpty { out.append(ChannelRail(id: "fav", title: trKey("Your favorites"), channels: mine.favorites)) }
        var used = Set<String>()
        for g in pinned where byGroup[g] != nil && used.insert(g).inserted { out.append(rail(g, byGroup[g]!.lazy.map { channels[$0] })) }
        let own = out.count
        let chosen = selected.filter { byCountry[$0] != nil }
        if chosen.isEmpty {
            for (i, t) in Self.themes.enumerated() where themed[i].count >= 3 {
                out.append(ChannelRail(id: "theme:\(t.key)", title: t.title, channels: themed[i].prefix(Self.railCap).map { channels[$0] }))
            }
            for g in topGroups where !used.contains(g) && out.count - own < Self.maxRails { out.append(rail(g, byGroup[g]!.lazy.map { channels[$0] })) }
            return out
        }
        for code in chosen.prefix(6) {
            var groups: [String: [LiveChannel]] = [:], order: [String] = []
            for ch in byCountry[code]! {
                if groups[ch.groupName] == nil { order.append(ch.groupName) }
                groups[ch.groupName, default: []].append(ch)
            }
            for g in order.filter({ !Self.junk.test($0) }).stableSorted(by: { groups[$0]!.count > groups[$1]!.count }) where out.count - own < Self.maxRails {
                out.append(rail(g, groups[g]!, country: code))
            }
        }
        return out
    }
}

/// A playlist's channels as one viewer sees them: their order, their groups, what they hid.
public struct Lineup: Sendable {
    public let channels: [LiveChannel]
    public let groups: [String]
    public let counts: [String: Int]
    public let logos: [String: String]
    /// Every channel's name and group in lower case, for searching.
    private let texts: [String]

    /// The part that only changes with the playlist and the settings.
    public struct Base: Sendable {
        let channels: [LiveChannel]
        let groups: [String]
        public init(_ playlist: LivePlaylist, relevance: GroupRelevance) {
            let live = playlist.channels.filter(VodKind.isLive)
            channels = relevance.sorted(live)
            groups = relevance.sorted(Array(Set(live.compactMap(\.group.given))))
        }
    }

    public init(_ base: Base, pins: [String], plays: [String: Int], prefs: GroupPrefs) {
        var all = ChannelOrder.channels(base.channels, pinned: pins, plays: plays)
        if !prefs.hidden.isEmpty {
            let hidden = Set(prefs.hidden)
            all = all.filter { !hidden.contains($0.groupName) }
        }
        var n: [String: Int] = [:], art: [String: String] = [:]
        for ch in all {
            let g = ch.groupName
            n[g, default: 0] += 1
            if art[g] == nil, let a = ch.art { art[g] = a }
        }
        channels = all; groups = ChannelOrder.groups(base.groups, prefs); counts = n; logos = art
        texts = all.map { "\($0.name) \($0.group ?? "")".lowercased() }
    }

    /// The channels of `group` (nil for all) that `query` finds.
    public func find(group: String?, query: String) -> [LiveChannel] {
        let q = JS.lowercased(JS.trim(query))
        if q.isEmpty { return group == nil ? channels : channels.filter { $0.groupName == group } }
        let arabic = ArabicText.has(q) ? ArabicText.normalized(q) : nil
        return channels.indices.compactMap { i in
            if let group, channels[i].groupName != group { return nil }
            if texts[i].utf8Contains(q) { return channels[i] }
            if let arabic, ArabicText.has(texts[i]) { return ArabicText.normalized(texts[i]).utf8Contains(arabic) ? channels[i] : nil }
            return nil
        }
    }
}
