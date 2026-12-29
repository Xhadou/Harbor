import CoreGraphics
import Foundation

/// How several channels share the page (lib/multiview/store.ts).
public enum MultiviewLayout: String, CaseIterable, Sendable {
    case one = "1", side = "2", stacked = "2v", three = "3", four = "2x2"

    public var count: Int {
        switch self {
        case .one: 1
        case .side, .stacked: 2
        case .three: 3
        case .four: 4
        }
    }
}

/// The layout and where its lines were dragged to, in percent, under the released app's keys.
public struct MultiviewPlan: Equatable, Sendable {
    public static let slots = 4
    public static let gap: CGFloat = 12

    public enum Line: String, CaseIterable, Sendable {
        case split, row = "split-row", row2 = "split-row2", first = "split3a", second = "split3b"

        public var range: ClosedRange<Double> {
            switch self {
            case .split, .row, .row2: 28...72
            case .first: 20...70
            case .second: 25...90
            }
        }
        var middle: Double { self == .first ? 33.3 : 50 }
        /// It moves sideways.
        public var isUpright: Bool { self != .row && self != .row2 }
        var key: String { "harbor.multiview.\(rawValue)" }
        func held(_ n: Double) -> Double { n.isFinite ? min(range.upperBound, max(range.lowerBound, n)) : middle }
    }

    private static let layoutKey = "harbor.multiview.layout"
    public var layout: MultiviewLayout
    private var at: [Line: Double] = [:]

    public init(_ store: Store? = nil) {
        layout = store?.string(Self.layoutKey).flatMap(MultiviewLayout.init) ?? .four
        for l in Line.allCases { if let v = store?.string(l.key) { at[l] = l.held(Double(v) ?? .nan) } }
    }

    public subscript(_ l: Line) -> Double {
        get { at[l] ?? l.middle }
        set { at[l] = l.held(newValue) }
    }

    public func save(_ store: Store) {
        store.set(layout.rawValue, for: Self.layoutKey)
        for (l, v) in at { store.set(JS.string(v), for: l.key) }
    }

    /// The two rows at one height, between where they were.
    public mutating func alignRows() {
        let v = (self[.row] + self[.row2]) / 2
        self[.row] = v; self[.row2] = v
    }

    public struct Frames: Equatable, Sendable {
        public var tiles: [CGRect]
        /// The gaps that can be dragged, and how long the way is that 100 % stands for.
        public var lines: [(line: Line, frame: CGRect, whole: CGFloat)]
        /// Where all four meet.
        public var corner: CGPoint?

        public static func == (a: Frames, b: Frames) -> Bool { a.tiles == b.tiles && a.corner == b.corner }
    }

    public func frames(in size: CGSize) -> Frames {
        let w = max(0, size.width), h = max(0, size.height), whole = CGRect(x: 0, y: 0, width: w, height: h)
        func cut(_ r: CGRect, _ l: Line) -> (CGRect, CGRect, (line: Line, frame: CGRect, whole: CGFloat)) {
            let share = CGFloat(self[l] / 100)
            if l.isUpright {
                let free = max(0, r.width - Self.gap), a = (free * share).rounded()
                return (CGRect(x: r.minX, y: r.minY, width: a, height: r.height), CGRect(x: r.minX + a + Self.gap, y: r.minY, width: free - a, height: r.height),
                        (l, CGRect(x: r.minX + a, y: r.minY, width: Self.gap, height: r.height), free))
            }
            let free = max(0, r.height - Self.gap), a = (free * share).rounded()
            return (CGRect(x: r.minX, y: r.minY, width: r.width, height: a), CGRect(x: r.minX, y: r.minY + a + Self.gap, width: r.width, height: free - a),
                    (l, CGRect(x: r.minX, y: r.minY + a, width: r.width, height: Self.gap), free))
        }
        switch layout {
        case .one: return Frames(tiles: [whole], lines: [])
        case .side:
            let (a, b, l) = cut(whole, .split)
            return Frames(tiles: [a, b], lines: [l])
        case .stacked:
            let (a, b, l) = cut(whole, .row)
            return Frames(tiles: [a, b], lines: [l])
        case .three:
            let (a, rest, l) = cut(whole, .first), (b, c, m) = cut(rest, .second)
            return Frames(tiles: [a, b, c], lines: [l, m])
        case .four:
            // Down the left side, then down the right.
            let (left, right, l) = cut(whole, .split), (a, b, m) = cut(left, .row), (c, d, n) = cut(right, .row2)
            return Frames(tiles: [a, b, c, d], lines: [l, m, n], corner: CGPoint(x: l.frame.midX, y: (m.frame.midY + n.frame.midY) / 2))
        }
    }

    /// The tile an arrow key leads to: the nearest one on that side.
    public func next(from i: Int, dx: Int, dy: Int) -> Int? {
        let all = frames(in: CGSize(width: 1600, height: 900)).tiles
        guard all.indices.contains(i) else { return nil }
        let me = all[i]
        func far(_ r: CGRect) -> CGFloat { hypot(r.midX - me.midX, r.midY - me.midY) }
        return all.indices.filter { j in
            let r = all[j]
            guard j != i else { return false }
            return dx > 0 ? r.minX >= me.maxX : dx < 0 ? r.maxX <= me.minX : dy > 0 ? r.minY >= me.maxY && r.minX < me.maxX && r.maxX > me.minX : r.maxY <= me.minY && r.minX < me.maxX && r.maxX > me.minX
        }.min { far(all[$0]) < far(all[$1]) }
    }

    /// Which tile has the sound once one is closed: the first that still plays, else the first of all.
    public static func soundAfterClosing(_ slot: Int, sound: Int, filled: [Bool]) -> Int {
        guard sound == slot else { return sound }
        return filled.indices.first { $0 != slot && filled[$0] } ?? 0
    }
}

/// The channels of every playlist for one picker, each address once.
public struct ChannelPool: Sendable {
    public struct Shelf: Sendable, Identifiable {
        public var id: String
        public var channels: [LiveChannel]
        public var groups: [String]

        init(_ id: String, _ channels: [LiveChannel]) {
            self.id = id; self.channels = channels
            var seen = Set<String>()
            groups = channels.compactMap { c in c.group.flatMap { !$0.isEmpty && seen.insert($0).inserted ? $0 : nil } }
        }
    }

    /// At most this many are drawn (channel-picker.tsx).
    public static let shown = 240
    public let all: Shelf
    public let each: [Shelf]

    public init(_ playlists: [LivePlaylist], relevance: GroupRelevance) {
        var seen = Set<String>(), out: [LiveChannel] = []
        for p in playlists { for c in p.channels where VodKind.isLive(c) && seen.insert(c.url).inserted { out.append(c) } }
        all = Shelf("", relevance.sorted(out))
        each = playlists.map { p in Shelf(p.id, p.channels.filter(VodKind.isLive)) }
    }

    public func shelf(_ id: String?) -> Shelf { id.flatMap { i in each.first { $0.id == i } } ?? all }
}

extension ChannelPool.Shelf {
    public func find(group: String?, only: Set<String>?, query: String) -> [LiveChannel] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if group == nil, only == nil, q.isEmpty { return channels }
        return channels.filter { c in
            if let only, !only.contains(c.id) { return false }
            if let group, c.group != group { return false }
            return q.isEmpty || ArabicText.matches("\(c.name) \(c.group ?? "")", q)
        }
    }
}
