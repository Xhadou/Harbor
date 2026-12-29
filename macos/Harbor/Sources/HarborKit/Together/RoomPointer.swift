import Foundation

// Seeing each other's pointers on the pages people of a room both have open (together-cursors.tsx,
// provider.tsx).

/// Where someone's pointer is: a part of the page's width, and of its whole length, scrolled or not.
public struct RoomPointer: Hashable, Sendable, Identifiable {
    public var from: String
    public var name: String
    public var at: RoomPoint
    public var visible: Bool
    /// The page it is on, by the released app's name for it.
    public var page: String
    public var id: String { from }

    public init(from: String, name: String, at: RoomPoint, visible: Bool, page: String) {
        self.from = from; self.name = name; self.at = at; self.visible = visible; self.page = page
    }

    init?(_ m: JSON) {
        guard let from = m["from"]?.string, let x = m["x"]?.double, let y = m["y"]?.double, x.isFinite, y.isFinite else { return nil }
        self.init(from: from, name: m["name"]?.string ?? "", at: RoomPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1)), visible: m["visible"]?.bool ?? false, page: m["path"]?.string ?? "")
    }
}

/// The pointers of a room as they were last heard of.
public struct RoomPointers: Hashable, Sendable {
    static let life = 6000.0
    private var kept: [String: Kept] = [:]
    private struct Kept: Hashable, Sendable { var pointer: RoomPointer; var heard: Double }
    public init() {}

    public mutating func take(_ p: RoomPointer, now: Double) { kept[p.from] = Kept(pointer: p, heard: now) }
    /// Those who left, and those not heard of for a while.
    public mutating func prune(keeping people: Set<String>, now: Double) { kept = kept.filter { people.contains($0.key) && now - $0.value.heard <= Self.life } }
    public mutating func clear() { kept = [:] }
    public var isEmpty: Bool { kept.isEmpty }

    /// The others on this page, in an order that keeps.
    public func shown(on page: String, except own: String) -> [RoomPointer] {
        kept.values.map(\.pointer).filter { $0.visible && $0.from != own && $0.page == page }.sorted { $0.from < $1.from }
    }
}

/// When one's own pointer is told: as it moves, but seldom enough for the relay, and once more when
/// it has come to rest or gone.
public struct PointerPace: Sendable {
    static let every = 60.0
    public static let look = 800.0
    static let idle = 1500.0
    private var sentAt = -Double.infinity
    private var movedAt = 0.0
    /// The others know it is gone.
    public private(set) var hidden = true
    public init() {}

    /// Whether this move is to be told.
    public mutating func moves(now: Double) -> Bool {
        movedAt = now
        guard now - sentAt >= Self.every else { return false }
        sentAt = now
        hidden = false
        return true
    }

    /// Whether it has rested so long that it is to be taken away.
    public mutating func rests(now: Double) -> Bool { now - movedAt > Self.idle ? leaves() : false }

    public mutating func leaves() -> Bool {
        guard !hidden else { return false }
        hidden = true
        return true
    }
}
