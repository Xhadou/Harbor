import Foundation

/// What was found and by whom, before and after the same source twice became one (source-diagnostic.tsx).
public struct SourceTally: Sendable, Hashable {
    public struct Found: Sendable, Hashable { public var name: String, count: Int }
    public var cached = 0, kept = 0
    /// Most first.
    public var found: [Found] = []
    public var total: Int { found.reduce(0) { $0 + $1.count } }

    public init() {}
    public init(raw: [AddonStream], kept: [ScoredStream]) {
        self.kept = kept.count
        cached = kept.count { s in
            let p = s.parsed
            return p.stream.url != nil || p.cached.values.contains(true) || p.inLibrary.values.contains(true) || StreamCached.hasCachedMarker(p.stream)
        }
        var at: [String: Int] = [:]
        for s in raw.isEmpty ? kept.map(\.parsed.stream) : raw {
            let name = s.addonName.isEmpty ? s.addonId : s.addonName
            if let i = at[name] { found[i].count += 1 } else { at[name] = found.count; found.append(Found(name: name, count: 1)) }
        }
        found = StreamScoring.stableSorted(found) { Double($1.count - $0.count) }
    }
}
