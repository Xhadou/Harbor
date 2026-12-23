import Foundation

// Drawing on the picture together (draw-canvas.tsx, use-draw-mode.ts): lines are sent as they are
// drawn, in parts of the picture rather than of the window, and fade by themselves.

public struct RoomPoint: Hashable, Sendable {
    /// 0 to 1 across the picture and down it.
    public var x: Double, y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    func isFar(from p: RoomPoint) -> Bool { (x - p.x) * (x - p.x) + (y - p.y) * (y - p.y) >= 0.004 * 0.004 }
}

/// One step of drawing, as the room passes it on.
public struct RoomPen: Hashable, Sendable {
    public enum Phase: String, Sendable { case start, point, end, clear }
    public var stroke: String
    public var phase: Phase
    public var point: RoomPoint?
    public var color: String?
    /// What is watched: a line drawn on another episode isn't shown.
    public var place: String

    public init(stroke: String = "", phase: Phase, point: RoomPoint? = nil, color: String? = nil, place: String) {
        self.stroke = stroke; self.phase = phase; self.point = point; self.color = color; self.place = place
    }

    init?(_ m: JSON) {
        guard let phase = m["phase"]?.string.flatMap(Phase.init), let place = m["path"]?.string else { return nil }
        let point: RoomPoint? = if let x = m["x"]?.double, let y = m["y"]?.double, x.isFinite, y.isFinite { RoomPoint(x: x, y: y) } else { nil }
        self.init(stroke: m["strokeId"]?.string ?? "", phase: phase, point: point, color: m["color"]?.string, place: place)
    }

    var parts: [(String, JSON)] {
        [("strokeId", .string(stroke)), ("phase", .string(phase.rawValue))] + (point.map { [("x", JSON($0.x)), ("y", JSON($0.y))] } ?? [])
            + (color.map { [("color", .string($0))] } ?? []) + [("path", .string(place))]
    }

    /// The released app's name for the film a player has open (view.tsx, syncFrameKey).
    public static func place(_ f: RoomFilm) -> String { "player:\(f.id)" + (f.episode.map { ":\($0.season):\($0.episode)" } ?? "") }
}

public struct RoomStroke: Hashable, Sendable, Identifiable {
    public let id: String
    public let author: String
    public let name: String
    public let color: String?
    public let born: Double
    public internal(set) var points: [RoomPoint]

    /// Whole for a while, then gone.
    public func opacity(now: Double) -> Double {
        let t = (now - born) / RoomDrawing.life
        return t <= 0.6 ? 1 : max(0, 1 - (t - 0.6) / 0.4)
    }
}

public struct RoomDrawing: Hashable, Sendable {
    public static let life = 9000.0
    /// What a room can put on the screen at most, whatever it sends.
    static let mostStrokes = 120, mostPoints = 3000

    public private(set) var strokes: [RoomStroke] = []
    public init() {}

    public mutating func take(_ p: RoomPen, from author: String, name: String, now: Double) {
        prune(now)
        if p.phase == .clear { return strokes = [] }
        guard let to = p.point, !p.stroke.isEmpty else { return }
        // The bars beside the picture can be drawn on too; no further.
        let at = RoomPoint(x: min(max(to.x, -2), 3), y: min(max(to.y, -2), 3))
        if let i = strokes.firstIndex(where: { $0.id == p.stroke }) {
            // A line belongs to whoever began it.
            guard strokes[i].author == author, strokes[i].points.count < Self.mostPoints else { return }
            strokes[i].points.append(at)
        } else {
            if strokes.count >= Self.mostStrokes { strokes.removeFirst() }
            strokes.append(RoomStroke(id: p.stroke, author: author, name: name, color: p.color, born: now, points: [at]))
        }
    }

    public mutating func prune(_ now: Double) { if strokes.contains(where: { now - $0.born >= Self.life }) { strokes.removeAll { now - $0.born >= Self.life } } }
    public mutating func clear() { strokes = [] }

    /// Whether the hand has moved far enough for another point.
    public func moves(_ stroke: String, to p: RoomPoint) -> Bool { strokes.first { $0.id == stroke }?.points.last.map(p.isFar) ?? true }
}

extension PictureFill {
    /// Where the picture stands in a view, so that a line drawn on a face is on that face for everyone.
    public func box(in view: CGSize, picture: CGSize) -> CGRect {
        let all = CGRect(origin: .zero, size: view)
        guard view.width > 0, view.height > 0, picture.width > 0, picture.height > 0, !mode.stretch else { return all }
        let scale = min(view.width / picture.width, view.height / picture.height)
        var w = picture.width * scale, h = picture.height * scale
        if let pan = Double(mode.panscan), pan > 0 {
            // Up to where no bar is left.
            let full = max(view.width / w, view.height / h), k = 1 + (full - 1) * pan
            w *= k; h *= k
        }
        if mode.id == "zoom" { let k = pow(2, zoom); w *= k; h *= k }
        return CGRect(x: (view.width - w) / 2, y: (view.height - h) / 2, width: w, height: h)
    }
}
