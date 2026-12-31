import Foundation

// The Table: a source list to sort and filter (play-picker/modern/modern-rules.ts).

public struct TableSort: Sendable, Hashable {
    public enum Key: String, Sendable, CaseIterable { case name, resolution, seeders, size }
    public enum Direction: String, Sendable { case asc, desc }
    public var key: Key
    public var dir: Direction

    public init(_ key: Key, _ dir: Direction) { self.key = key; self.dir = dir }

    /// The stored sort is not checked when settings are loaded, so it is checked here.
    public init?(_ stored: JSON?) {
        guard let o = stored?.object, let key = o["key"]?.string.flatMap(Key.init), let dir = o["dir"]?.string.flatMap(Direction.init) else { return nil }
        self.init(key, dir)
    }

    public var stored: JSON { ["key": .string(key.rawValue), "dir": .string(dir.rawValue)] }

    /// Which way a heading sorts first.
    public static func first(_ key: Key) -> Direction { key == .name ? .asc : .desc }

    /// A heading goes its usual way, then the other one, then back to the page's own order (nil).
    public static func next(_ now: TableSort?, _ key: Key) -> TableSort? {
        let first = first(key)
        guard let now, now.key == key else { return TableSort(key, first) }
        return now.dir == first ? TableSort(key, first == .asc ? .desc : .asc) : nil
    }
}

public enum DubSub: String, Sendable {
    case dub, sub, dual

    private static let japanese = ["japanese", "jpn", "jp", "ja"], english = ["english", "eng", "en"]

    public static func of(_ languages: [String], isAnime: Bool) -> DubSub? {
        guard isAnime, !languages.isEmpty else { return nil }
        let langs = languages.map { $0.lowercased() }
        func has(_ set: [String]) -> Bool { langs.contains { l in set.contains { l.contains($0) } } }
        return switch (has(english), has(japanese)) { case (true, true): .dual; case (true, false): .dub; case (false, true): .sub; default: nil }
    }
}

/// One source with everything the Table asks of it, read once: sorting and filtering go over these.
public struct TableSource: Sendable, Hashable, Identifiable {
    public var id: String
    public var source: ScoredStream
    public var title: SourceTitle
    public var line: SourceLine?
    public var words: [String]
    /// Nil where nothing says it: the parser answers "SD" when it read no resolution at all.
    public var resolution: Resolution?
    public var seeders: Double?
    public var size: Double?
    public var hasAtmos: Bool
    public var opensPage: Bool
    /// What the Table calls cached, whoever says so.
    public var startsAtOnce: Bool
    public var addonKey: String
    /// Never the addon's address, which can hold a key: empty where it has no name.
    public var addonName: String
    public var dubSub: DubSub?
    var values: [SourceTable.Dim: [String]]

    public static func == (a: TableSource, b: TableSource) -> Bool {
        a.id == b.id && a.source == b.source && a.addonName == b.addonName && a.dubSub == b.dubSub
    }
    public func hash(into h: inout Hasher) { h.combine(id) }
}

/// What only the texts of a source tell. It takes most of the time a row does, so it is read beside the
/// ranking (`FoundSources.readings`) and not where the rows are drawn.
public struct SourceReading: Sendable {
    fileprivate let of: ParsedStream
    fileprivate let title: SourceTitle, line: SourceLine?, words: [String], resolution: Resolution?, hasAtmos: Bool, startsAtOnce: Bool

    init(_ p: ParsedStream) {
        of = p
        title = SourceNames.title(p)
        line = SourceNames.line(p.stream)
        words = line?.kind == .file ? [] : SourceNames.words(p, all: !p.stream.opensPage)
        resolution = SourceTable.resolution(p)
        hasAtmos = SourceTable.hasAtmos(p)
        startsAtOnce = SourceTable.startsAtOnce(p)
    }

    /// By where they stood in the ranking.
    static func all(_ list: [ScoredStream]) -> [Int: SourceReading] {
        Dictionary(list.sideBySide { ($0.parsed.ordinal, SourceReading($0.parsed)) }) { a, _ in a }
    }
}

public enum SourceTable {
    public enum Dim: String, Sendable, CaseIterable { case release, dub, resolution, hdr, source, addon, codec, audio, availability }
    public typealias Filters = [Dim: String]

    public struct Option: Sendable, Hashable { public var value: String; public var count: Int }
    public struct Group: Sendable, Hashable, Identifiable { public var key: Dim; public var options: [Option]; public var id: Dim { key } }

    // MARK: Facts

    /// DTS-HD is a sound, an HD-CAM or HDTV can be any resolution, and 1.4k is a count.
    private static let aboveSD = SourceNames.mark(
        #"(?:480|720|1080|1440|2160|4320)[pi]|(?<!\d[.,])[48]k|[fqu]hd|(?<!(?:dts|true)[ .-])hd(?![ .-](?:ma|hra|audio|cam|ts|tc|tv|rip))"#)
    private static let calledSD = SourceNames.mark(#"sd|(?!480|720)\d{3}[pi]"#)
    /// What a label can say, in the values Harbor has; it has none for the last.
    private static let labelled: [(JSRegex, Resolution?)] = [
        (SourceNames.mark(#"2160[pi]|(?<!\d[.,])4k|u(?:ltra[ -]?)?hd"#), .k4),
        (SourceNames.mark(#"1080[pi]|f(?:ull[ -]?)?hd"#), .p1080),
        (SourceNames.mark(#"720[pi]"#), .p720),
        (SourceNames.mark(#"480[pi]"#), .p480),
        (calledSD, .sd),
        (SourceNames.mark(#"(?<!\d[.,])[28]k|qhd|unknown"#), nil),
    ]
    private static let numbered = SourceNames.mark(#"\d{3,4}[pi]"#)
    private static let atmos = SourceNames.mark("atmos")

    private static func texts(_ s: AddonStream) -> JSHaystack {
        JSHaystack([s.name, s.title, s.description, s.behaviorHints?.filename, s.behaviorHints?.fileName].map { $0 ?? "" }.joined(separator: "\n"))
    }

    /// Where the parser read no resolution, the one the addon's label says, outside of its own name and
    /// if no text says another number. Without one "SD" is no answer with nothing else read either, nor
    /// where the addon names a higher one.
    public static func resolution(_ p: ParsedStream) -> Resolution? {
        let s = p.stream
        if s.opensPage { return nil }
        if p.resolution != .sd { return p.resolution }
        let text = texts(s)
        let label = SourceNames.fileInLabel(s) != nil ? "" : s.name ?? ""
        let labels = [label, JS.split(label, s.addonName.isEmpty ? "\n" : s.addonName).joined(separator: "\n")].map { JSHaystack($0) }
        let said = labelled.filter { rx, _ in labels.allSatisfy { rx.test($0) } }
        let numbers = numbered.allMatches(text).map { text.string($0.start..<$0.end) }
        if said.count == 1, numbers.allSatisfy({ said[0].0.test($0) }) { return said[0].1 }
        let nothingRead = p.source == .other && p.codec == .other && p.hdrFormat == nil && p.audio.codec == .other
        return nothingRead || (aboveSD.test(text) && !calledSD.test(text)) ? nil : .sd
    }

    /// Harbor's parser keeps one codec of a sound, and Atmos comes on top of these two.
    public static func hasAtmos(_ p: ParsedStream) -> Bool {
        let c = p.audio.codec
        return c == .atmos || ((c == .ddPlus || c == .trueHD) && !atmos.test(p.stream.addonName) && atmos.test(texts(p.stream)))
    }

    /// Whether a debrid's library has it, a check or the addon calls it cached, or it is a link its
    /// addon does not call uncached. A web page is never cached, whatever signs it has.
    public static func startsAtOnce(_ p: ParsedStream) -> Bool {
        let s = p.stream
        if s.opensPage { return false }
        return isCachedAnywhere(p) || p.inLibrary.values.contains(true) || isReadyLink(s)
    }

    public static func isCachedAnywhere(_ p: ParsedStream) -> Bool { p.cached.values.contains(true) || StreamCached.hasCachedMarker(p.stream) }

    static func isReadyLink(_ s: AddonStream) -> Bool { JS.truthy(s.url) && !JS.truthy(s.infoHash) && !StreamCached.hasUncachedMarker(s) }

    // MARK: The filters' values

    static let resolutions = Resolution.allCases.map(\.rawValue)

    static let order: [Dim: [String]] = [
        .release: ["single", "batch"], .dub: ["sub", "dub", "dual"], .resolution: resolutions,
        .hdr: ["Dolby Vision", "HDR10+", "HDR10", "HLG", "SDR"],
        .source: ["Remux", "BluRay", "WEB-DL", "WEBRip", "HDTV", "CAM"], .codec: ["HEVC", "AV1", "AVC"],
        .audio: ["Atmos", "TrueHD", "DTS-HD", "DTS", "DD+"], .availability: ["Cached", "Debrid", "P2P"],
    ]

    static func hdrNames(_ f: HDRFormat?) -> [String] {
        switch f {
        case nil: ["SDR"]
        case .dv?: ["Dolby Vision"]
        case .dvHDR10?: ["Dolby Vision", "HDR10"]
        case let f?: [f.rawValue]
        }
    }

    static func sourceGroup(_ s: Source) -> String? {
        switch s {
        case .remux: "Remux"
        case .bluRay, .bdRip: "BluRay"
        case .webDL: "WEB-DL"
        case .webRip, .hdRip: "WEBRip"
        case .hdtv, .dvdRip: "HDTV"
        case .cam, .ts, .hdts, .tc, .scr: "CAM"
        case .other: nil
        }
    }

    static func audioGroup(_ c: AudioCodec) -> String? {
        switch c {
        case .atmos, .trueHD, .dts, .ddPlus: c.rawValue
        case .dtsHDMA: "DTS-HD"
        default: nil
        }
    }

    /// The addons by the instance asked, each under a name of its own: two of one name say which
    /// service they are set up with.
    static func addonNames(_ list: [ScoredStream]) -> [String: String] {
        var names: [String: (name: String, url: String?)] = [:]
        for s in list where names[s.instanceKey] == nil { names[s.instanceKey] = (s.parsed.stream.addonName, s.parsed.stream.addonUrl) }
        let times = Dictionary(grouping: names.values, by: \.name).mapValues(\.count)
        return names.mapValues { times[$0.name]! > 1 ? "\($0.name) · \(configHint($0.url))" : $0.name }
    }

    private static func configHint(_ url: String?) -> String {
        let u = url?.lowercased() ?? ""
        for (key, name) in [("torbox=", "TorBox"), ("realdebrid=", "RealDebrid"), ("alldebrid=", "AllDebrid"), ("premiumize=", "Premiumize"),
                            ("debridlink=", "DebridLink"), ("easydebrid=", "EasyDebrid"), ("offcloud=", "Offcloud")] where u.contains(key) { return name }
        return "P2P"
    }

    /// Reads every source once, those of `known` not at all. Ids tell equal sources apart by their place among their equals.
    public static func read(_ list: [ScoredStream], isEpisode: Bool, isAnime: Bool, marksDub: Bool = true, known: [Int: SourceReading] = [:]) -> [TableSource] {
        let names = addonNames(list)
        var seen: [String: Int] = [:]
        return list.map { s in
            let p = s.parsed, page = p.stream.opensPage, key = s.instanceKey
            let dub = marksDub && !page ? DubSub.of(p.audioLanguages, isAnime: isAnime) : nil
            let text = known[p.ordinal].flatMap { $0.of == p ? $0 : nil } ?? SourceReading(p)
            let resolution = text.resolution, atmos = text.hasAtmos, ready = text.startsAtOnce
            var v: [Dim: [String]] = [.addon: [key]]
            if !page {
                if isEpisode { v[.release] = [p.seasonPack ? "batch" : "single"] }
                v[.dub] = dub.map { [$0.rawValue] }
                v[.resolution] = resolution.map { [$0.rawValue] }
                v[.hdr] = hdrNames(p.hdrFormat)
                v[.source] = sourceGroup(p.source).map { [$0] }
                v[.codec] = order[.codec]!.contains(p.codec.rawValue) ? [p.codec.rawValue] : nil
                v[.audio] = audioGroup(p.audio.codec).map { $0 != "Atmos" && atmos ? [$0, "Atmos"] : [$0] }
                v[.availability] = [ready ? "Cached" : StreamCached.isP2p(p.stream, cached: p.cached) ? "P2P" : "Debrid"]
            }
            let id = s.rowKey, nth = seen[id, default: 0]
            seen[id] = nth + 1
            return TableSource(id: nth == 0 ? id : "\(id)|\(nth)", source: s, title: text.title, line: text.line,
                               words: text.words, resolution: resolution,
                               seeders: page ? nil : p.seeders.flatMap { $0 >= 0 ? $0 : nil }, size: page ? nil : p.size.flatMap { $0 > 0 ? $0 : nil },
                               hasAtmos: atmos, opensPage: page, startsAtOnce: ready, addonKey: key, addonName: names[key] ?? "", dubSub: dub, values: v)
        }
    }

    // MARK: Condensed

    public struct Step: Sendable, Hashable, Identifiable {
        public var tier: Tier
        public var source: TableSource
        public var id: Tier { tier }
    }

    /// The best source of every quality there is, best quality first: what starts at once before the rest.
    public static func steps(_ all: [TableSource]) -> [Step] {
        let plays = all.filter { !$0.opensPage }
        return Tier.allCases.compactMap { t in
            let here = plays.filter { $0.source.tier == t }
            return (here.first(where: \.startsAtOnce) ?? here.first).map { Step(tier: t, source: $0) }
        }
    }

    public struct AddonCount: Sendable, Hashable, Identifiable {
        public var key: String, name: String, count: Int
        public var id: String { key }
    }

    /// Who the sources come from, in the order they first turn up.
    public static func addons(_ all: [TableSource]) -> [AddonCount] {
        var out: [AddonCount] = []
        for s in all {
            if let i = out.firstIndex(where: { $0.key == s.addonKey }) { out[i].count += 1 } else { out.append(AddonCount(key: s.addonKey, name: s.addonName, count: 1)) }
        }
        return out
    }

    // MARK: Sorting

    private static func compare(_ a: String, _ b: String) -> Int {
        a.compare(b, options: [.caseInsensitive, .numeric, .widthInsensitive], locale: .current).rawValue
    }

    /// Sources without the sorted value stay at the end in both directions.
    public static func sort(_ list: [TableSource], _ sort: TableSort?) -> [TableSource] {
        guard let sort else { return list }
        let way = sort.dir == .asc ? 1 : -1
        func last(_ a: Bool, _ b: Bool) -> Double { a == b ? 0 : a ? 1 : -1 }
        return StreamScoring.stableSorted(list) { a, b in
            if sort.key == .name {
                let x = a.title.text, y = b.title.text
                return x.isEmpty || y.isEmpty ? last(x.isEmpty, y.isEmpty) : Double(compare(x, y) * way)
            }
            guard let x = number(a, sort.key), let y = number(b, sort.key) else { return last(number(a, sort.key) == nil, number(b, sort.key) == nil) }
            return (x - y) * Double(way)
        }
    }

    private static func number(_ s: TableSource, _ key: TableSort.Key) -> Double? {
        switch key {
        case .resolution: s.resolution.map { Double(resolutions.count - resolutions.firstIndex(of: $0.rawValue)!) }
        case .seeders: s.seeders
        case .size: s.size
        case .name: nil
        }
    }

    // MARK: Filtering

    static func matches(_ s: TableSource, _ key: Dim, _ filters: Filters) -> Bool {
        filters[key].map { s.values[key]?.contains($0) == true } ?? true
    }

    /// `noneCached`: "Cached only" is on and nothing in the list is cached, so none of it is shown.
    public static func filter(_ list: [TableSource], _ filters: Filters, noneCached: Bool = false) -> [TableSource] {
        if noneCached { return [] }
        return filters.isEmpty ? list : list.filter { s in filters.keys.allSatisfy { matches(s, $0, filters) } }
    }

    private static let alwaysBehindMore: Set<Dim> = [.codec, .audio, .availability]

    /// A choice is counted with the other groups as they are. A group whose filter is on stays, with the
    /// chosen value, so that a filter can always be let go.
    public static func groups(_ list: [TableSource], _ filters: Filters, noneCached: Bool = false) -> (main: [Group], more: [Group]) {
        var tally: [Dim: [String: Int]] = [:], met: [Dim: [String]] = [:], names: [String: String] = [:]
        for s in list {
            let misses = filters.keys.filter { !matches(s, $0, filters) }
            for key in Dim.allCases {
                let counted = !noneCached && (misses.isEmpty || misses == [key])
                for v in s.values[key] ?? [] {
                    if tally[key]?[v] == nil { met[key, default: []].append(v) }
                    tally[key, default: [:]][v, default: 0] += counted ? 1 : 0
                }
            }
            names[s.addonKey] = s.addonName
        }
        var main: [Group] = [], more: [Group] = []
        for key in Dim.allCases {
            var values = met[key] ?? []
            if let on = filters[key], !values.contains(on) { values.append(on) }
            if values.count < 2, filters[key] == nil { continue }
            let group = Group(key: key, options: ordered(key, values, names).map { Option(value: $0, count: tally[key]?[$0] ?? 0) })
            if alwaysBehindMore.contains(key) { more.append(group) } else { main.append(group) }
        }
        if main.count > 5, let i = main.firstIndex(where: { $0.key == .source }) { more.insert(main.remove(at: i), at: 0) }
        return (main, more)
    }

    private static func ordered(_ key: Dim, _ values: [String], _ names: [String: String]) -> [String] {
        if key == .addon {
            return StreamScoring.stableSorted(values) { a, b in
                guard let x = names[a], let y = names[b] else { return names[a] == nil ? (names[b] == nil ? 0 : 1) : -1 }
                let c = compare(x, y)
                return Double(c != 0 ? c : compare(a, b))
            }
        }
        let order = order[key] ?? []
        func place(_ v: String) -> Int { order.firstIndex(of: v) ?? order.count }
        return StreamScoring.stableSorted(values) { Double(place($0) - place($1)) }
    }
}

extension ScoredStream {
    /// The addon as installed: the same one can be there twice, set up differently.
    public var instanceKey: String { parsed.stream.addonUrl ?? parsed.stream.addonId }

    /// What stays the same of a source while the list around it changes. One torrent can be offered
    /// behind several links.
    public var rowKey: String {
        let s = parsed.stream
        let what = JS.truthy(s.infoHash) ? "h:\(s.infoHash!):\(s.fileIdx.map(JS.string) ?? "")" : "u:\(s.url ?? s.title ?? s.name ?? "")"
        return "\(instanceKey)|\(s.addonId):\(what)|\(s.url ?? s.externalUrl ?? s.ytId ?? "")"
    }
}
