import Foundation

/// The Catalogues page's list (use-catalog-list.ts): what the search and the filters leave of it, the
/// pinned ones first and in their order, the others under their addon.
public struct CatalogueList: Sendable {
    public struct Source: Hashable, Sendable, Identifiable {
        public let name: String
        public let logo: String?
        public var catalogues: [AddonCatalogue]
        public var id: String { name }
    }

    public struct Filter: Hashable, Sendable {
        public var query = ""
        public var type: String?
        public var addon: String?
        public init(query: String = "", type: String? = nil, addon: String? = nil) { self.query = query; self.type = type; self.addon = addon }
    }

    public let all: [AddonCatalogue]
    public let filtered: [AddonCatalogue]
    public let pinned: [AddonCatalogue]
    /// Neither pinned nor hidden.
    public let shown: [Source]
    /// Not pinned: what the list being arranged has below the pinned ones, the hidden among them.
    public let rest: [Source]

    public init(_ all: [AddonCatalogue], filter: Filter = Filter(), pinned: [String] = [], hidden: Set<String> = []) {
        self.all = all
        let q = filter.query.trimmed.lowercased()
        filtered = all.filter { c in
            (filter.type == nil || c.type == filter.type) && (filter.addon == nil || c.addon == filter.addon) && (q.isEmpty || "\(c.name) \(c.addon)".lowercased().contains(q))
        }
        let byKey = Dictionary(filtered.map { ($0.key, $0) }) { $1 }
        self.pinned = pinned.compactMap { byKey[$0] }
        let pins = Set(pinned)
        rest = Self.sources(filtered.filter { !pins.contains($0.key) })
        shown = Self.sources(filtered.filter { !pins.contains($0.key) && !hidden.contains($0.key) })
    }

    public var types: [String] { var seen = Set<String>(); return all.map(\.type).filter { seen.insert($0).inserted } }
    public var addons: [Source] { Self.sources(all) }

    private static func sources(_ list: [AddonCatalogue]) -> [Source] {
        var out: [Source] = [], at: [String: Int] = [:]
        for c in list {
            if let i = at[c.addon] { out[i].catalogues.append(c); continue }
            at[c.addon] = out.count
            out.append(Source(name: c.addon, logo: c.logo, catalogues: [c]))
        }
        return out
    }

    /// `catalogsPinned` with one a place up or down.
    public static func move(_ pinned: [String], _ key: String, by: Int) -> [String] {
        guard let i = pinned.firstIndex(of: key), pinned.indices.contains(i + by) else { return pinned }
        var out = pinned
        out.swapAt(i, i + by)
        return out
    }

    /// `key` in the list, or out of it: `catalogsPinned` and `catalogsHidden`.
    public static func flip(_ list: [String], _ key: String) -> [String] { list.contains(key) ? list.filter { $0 != key } : list + [key] }
}

extension PinnedCatalogues {
    /// The rows of a page the released app builds at once (pinned-catalogs-rows.ts): thirty titles, none that is empty.
    public func shelves(_ section: Section, _ browsing: Browsing) async -> [BrowseRow] {
        let specs = browsing.held(rows(section, browsing))
        let found = await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, s) in specs.enumerated() { group.addTask { (i, (try? await s.fetch(1)) ?? []) } }
            var out = [[Meta]](repeating: [], count: specs.count)
            for await (i, list) in group { out[i] = list }
            return out
        }
        return zip(specs, found).compactMap { s, items in
            var seen = Set<String>()
            let once = items.filter { seen.insert($0.id).inserted }.prefix(30)
            return once.isEmpty ? nil : BrowseRow(key: s.key, title: s.title, items: Array(once))
        }
    }
}
