import Foundation

// The List: one addon's sources or all, menus for what tells them apart, and an order of its own
// (play-picker/stremio-layout.tsx, stream-facets.ts).

extension SourceTable {
    /// One menu over the List: what can be chosen now, each with its count, and how many there are without a choice.
    public struct Menu: Sendable, Hashable, Identifiable {
        public var key: Dim, options: [Option], total: Int
        public var id: Dim { key }
    }

    static let menuKeys: [Dim] = [.resolution, .source, .codec, .hdr, .audio, .availability]

    /// Read with the List's own, coarser values: four resolutions, HDR or not, one sound each.
    public static func readList(_ list: [ScoredStream], isEpisode: Bool, isAnime: Bool, marksDub: Bool = true, known: [Int: SourceReading] = [:]) -> [TableSource] {
        read(list, isEpisode: isEpisode, isAnime: isAnime, marksDub: marksDub, known: known).map { row in
            var row = row
            let p = row.source.parsed
            var v = row.values.filter { $0.key == .addon || $0.key == .codec }
            v[.resolution] = [[.k4, .p1080, .p720].contains(p.resolution) ? p.resolution.rawValue : "SD"]
            v[.source] = sourceGroup(p.source).map { [$0] }
            v[.codec] = ["HEVC", "AV1", "AVC"].contains(p.codec.rawValue) ? [p.codec.rawValue] : nil
            v[.hdr] = [p.hdrFormat == nil ? "SDR" : "HDR"]
            v[.audio] = audioGroup(p.audio.codec).map { [$0] }
            v[.availability] = [StreamCached.isP2p(p.stream, cached: p.cached) ? "P2P" : p.cached.values.contains(true) ? "Cached" : "Debrid"]
            row.values = v
            return row
        }
    }

    /// The menus over `list` (one addon's, or all), counted with the others' choices as they are. A menu with
    /// one thing to choose is none, unless it is what narrows the list.
    public static func menus(_ list: [TableSource], _ filters: Filters) -> [Menu] {
        menuKeys.compactMap { key in
            let rest = list.filter { s in filters.keys.allSatisfy { $0 == key || matches(s, $0, filters) } }
            var counts: [String: Int] = [:]
            for s in rest { for v in s.values[key] ?? [] { counts[v, default: 0] += 1 } }
            let options = (key == .hdr ? ["HDR", "SDR"] : order[key]!).compactMap { v in counts[v].map { Option(value: v, count: $0) } }
            return options.count >= 2 || filters[key] != nil ? Menu(key: key, options: options, total: rest.count) : nil
        }
    }

    /// The choices that still name something in the list: one that names nothing any more is let go.
    public static func holding(_ filters: Filters, _ list: [TableSource]) -> Filters {
        var kept = filters
        while let gone = menus(list, kept).first(where: { m in kept[m.key].map { on in !m.options.contains { $0.value == on } } ?? false }) { kept[gone.key] = nil }
        return kept
    }

    private static let mustFetch = JSRegex(#"[⏳⌛⬇⏬🔽]|\bdownload(ing)?\b|\bqueued?\b|\bnot[\s_-]?cached\b"#, "iu")
    private static let instant = JSRegex(#"\binstant\b"#)

    /// The List's order. `ranked`: as the page ranks it already, by the addons' order or a party's host;
    /// else by addon (`rank`: their addresses in order), with what has to be fetched first after the rest.
    public static func listed(_ list: [TableSource], _ filters: Filters, by sort: SourceSort, addon: String? = nil, ranked: Bool, rank: [String: Int]) -> [TableSource] {
        let here = filter(addon.map { a in list.filter { $0.addonKey == a } } ?? list, filters)
        if sort != .default { return SourceDescription.sort(here, by: sort) }
        if addon != nil || ranked { return here }
        let keyed = here.map { s -> (row: TableSource, key: [Int]) in
            let p = s.source.parsed.stream, words = [p.name, p.title, p.description].map { $0 ?? "" }.joined(separator: " ")
            let shop = p.addonId.range(of: "watchhub", options: .caseInsensitive) != nil || p.addonName.range(of: "watchhub", options: .caseInsensitive) != nil
            let ready = instant.test(JS.lowercased(words)) || words.unicodeScalars.contains("⚡")
            return (s, [shop ? 1 : 0, mustFetch.test(words) ? 1 : 0, rank[p.addonUrl ?? ""] ?? 9999, ready ? 0 : 1])
        }
        return StreamScoring.stableSorted(keyed) { a, b in
            for (x, y) in zip(a.key, b.key) where x != y { return Double(x - y) }
            return 0
        }.map(\.row)
    }

    /// The addons to choose from, in the order they are installed.
    public static func addons(_ all: [TableSource], rank: [String: Int]) -> [AddonCount] {
        StreamScoring.stableSorted(addons(all)) { Double((rank[$0.key] ?? Int.max / 2) - (rank[$1.key] ?? Int.max / 2)) }
    }
}
