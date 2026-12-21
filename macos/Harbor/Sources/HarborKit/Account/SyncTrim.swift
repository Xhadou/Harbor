import Foundation

/// The service's per-document limits (src/lib/profile-sync/limits.ts, service/src/sync.ts).
public enum SyncLimits {
    private static let kb = 1024

    /// Bytes the service accepts for the document under `key` ("<scope>:<section>").
    public static func limit(_ key: String) -> Int {
        switch key.substringAfterLast(":") {
        case "settings": 32 * kb
        case "theme": 8 * kb
        case "playerlayout": 16 * kb
        default: 96 * kb
        }
    }

    /// What a write aims for: 5% under the limit, as the Mac does.
    public static func budget(_ key: String) -> Int { Int(Double(limit(key)) * 0.95) }
}

/// `payload` fitted to the budget; `dropped` counts the entries and removal records given up for it.
public struct Trimmed: Sendable, Equatable {
    public let payload: JSON.Object
    public let dropped: Int
}

private struct Candidate {
    let store: String
    let key: String
    let t: Int
}

private func candidates(_ payload: JSON.Object, field: String) -> [Candidate] {
    var all: [Candidate] = []
    for (store, v) in payload {
        guard let section = v.object?[field]?.object else { continue }
        for (key, e) in section {
            let time = (field == "items" ? e.object?["t"] : e)?.millis ?? 0
            all.append(Candidate(store: store, key: key, t: time))
        }
    }
    // Oldest first, and entries of equal age stay in the order they were found.
    return all.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
}

private func without(_ payload: JSON.Object, field: String, drop: [Candidate]) -> JSON.Object {
    var byStore: [String: Set<String>] = [:]
    for c in drop { byStore[c.store, default: []].insert(c.key) }
    var out = JSON.Object()
    for (store, v) in payload {
        guard let gone = byStore[store], var o = v.object else { out[store] = v; continue }
        o[field] = .object((o[field]?.object ?? JSON.Object()).removing(gone))
        out[store] = .object(o)
    }
    return out
}

/// Drops the oldest entries of the keyed stores (`{ items, gone }`, keyed-merge.ts) until
/// `sizeOf(payload)` is within `budget`, and answers what is left; the newest are kept. Removal
/// records are given up only once no entry is left, newest kept, since they are what stops an
/// older copy elsewhere bringing a title back. Nil when even that doesn't fit.
/// `sizeOf` is the real thing (sealed bytes), which is not proportional to the entry count, so
/// each round drops a bit more than the overshoot suggests and later rounds drop faster.
public func trimToBudget(_ payload: JSON.Object, budget: Int, sizeOf: (JSON.Object) -> Int) -> Trimmed? {
    var cur = payload
    var size = sizeOf(cur)
    var dropped = 0
    if size <= budget { return Trimmed(payload: cur, dropped: 0) }
    for field in ["items", "gone"] {
        var round = 0
        while true {
            let all = candidates(cur, field: field)
            if all.isEmpty { break }
            let over = Double(size - budget) / Double(size)
            var n = Int((Double(all.count) * (over + 0.05)).rounded(.up))
            if round >= 4 { n = max(n, all.count / 2) }
            round += 1
            n = min(max(n, 1), all.count)
            cur = without(cur, field: field, drop: Array(all.prefix(n)))
            dropped += n
            size = sizeOf(cur)
            if size <= budget { return Trimmed(payload: cur, dropped: dropped) }
        }
    }
    return nil
}
