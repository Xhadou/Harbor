import Foundation

/// "My List" of a card's menu (local-watchlist.tsx, media-list-store.tsx): each profile's own, on this
/// Mac alone, and Home's row "My Watchlist". Kept as the current app keeps it, what it doesn't know too.
public struct MyList: Sendable {
    public static func key(_ profile: String) -> String { "harbor.localwatchlist.v1.\(profile)" }
    /// The row's name in the arrangement of Home.
    public static let row = "harbor-watchlist"

    private var entries: [JSON]

    public init(_ text: String?) { entries = (text.flatMap { try? JSON(parsing: $0) }?.array ?? []).filter { Self.id($0) != nil } }

    private static func id(_ e: JSON) -> String? { e.string ?? e["id"]?.string }

    public func has(_ id: String) -> Bool { entries.contains { Self.id($0) == id } }

    public mutating func set(_ m: Meta, _ on: Bool, now: Int = nowMs()) {
        if !on { entries.removeAll { Self.id($0) == m.id }; return }
        guard !has(m.id) else { return }
        var e: JSON.Object = ["id": .string(m.id), "type": .string(m.type == "series" ? "series" : "movie"), "name": .string(m.name)]
        if let poster = m.poster { e["poster"] = .string(poster) }
        e["addedAt"] = JSON(now)
        entries.append(.object(e))
    }

    /// Newest first.
    public var titles: [Meta] {
        entries.map { e -> (Meta, Int) in
            let id = Self.id(e)!, series = e["type"]?.string.map { $0 == "series" } ?? (id.contains(":tv:") || id.contains(":series:"))
            return (Meta(id: id, type: series ? "series" : "movie", name: e["name"]?.string ?? "", poster: e["poster"]?.string), e["addedAt"]?.millis ?? 0)
        }.stableSorted { $0.1 > $1.1 }.map(\.0)
    }

    public var text: String { JSON.array(entries).serialized }
}
