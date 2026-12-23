import SwiftUI

/// The boat a voyage leaves on: the released app's drawn film (`voyage-boat.json`, made with After
/// Effects and exported by Bodymovin). Only what that one file uses is read: shapes, their fills and
/// strokes, trimmed lines, parents, and layers seen through the one above them.
@MainActor
final class BoatFilm {
    let rate: Double
    let frames: Double
    /// What the film is drawn within: the pier leaves at its edge.
    private let sheet: CGRect
    private let layers: [Layer]
    private let byIndex: [Int: Int]

    /// What a poster is drawn at in the film.
    static let poster = CGSize(width: 134.938, height: 211.844)

    static func load() -> BoatFilm? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Lists/voyage/voyage-boat.json"), let data = try? Data(contentsOf: url) else { return nil }
        return BoatFilm(data)
    }

    init?(_ data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let list = o["layers"] as? [[String: Any]], let rate = number(o["fr"]), let frames = number(o["op"]) else { return nil }
        self.rate = rate; self.frames = frames
        sheet = CGRect(x: 0, y: 0, width: number(o["w"]) ?? 1024, height: number(o["h"]) ?? 1024)
        layers = list.map(Layer.init)
        byIndex = Dictionary(layers.enumerated().map { ($1.index, $0) }) { a, _ in a }
    }

    // MARK: Where things are

    private func place(_ l: Layer, _ f: Double) -> CGAffineTransform {
        let own = l.transform.at(f)
        guard let p = l.parent, let i = byIndex[p] else { return own }
        return own.concatenating(place(layers[i], f))
    }

    /// Where each of the three posters stands, in the film's own space.
    func posters(at f: Double) -> [CGRect] {
        (0..<3).compactMap { n in
            layers.lazy.filter { $0.poster == n && $0.shows(f) }.map { l in
                let t = l.groups[0].transform.at(f).concatenating(self.place(l, f))
                return CGRect(x: -Self.poster.width / 2, y: -Self.poster.height / 2, width: Self.poster.width, height: Self.poster.height).applying(t)
            }.first { $0.width > 1 && $0.height > 1 }
        }
    }

    /// What the film fills while the boat sails, which the window is laid over.
    lazy var stage: CGRect = {
        var out = CGRect.null
        for f in [80.0, 110, 140] {
            for l in layers where l.shows(f) && !l.isMatte {
                let t = place(l, f)
                for g in l.groups { let p = g.path(f, trim: l.trim); if !p.isEmpty { out = out.union(p.applying(g.transform.at(f).concatenating(t)).boundingRect) } }
            }
        }
        return out
    }()

    /// From the film's space to a window of this size: as wide as the stage, which stands in its middle.
    func fit(_ size: CGSize) -> CGAffineTransform {
        guard stage.width > 0 else { return .identity }
        let k = size.width / stage.width
        return CGAffineTransform(translationX: -stage.midX, y: -stage.midY).concatenating(.init(scaleX: k, y: k)).concatenating(.init(translationX: size.width / 2, y: size.height / 2))
    }

    // MARK: Drawing

    func draw(_ f: Double, in context: inout GraphicsContext, size: CGSize, posters: [GraphicsContext.ResolvedImage]) {
        context.concatenate(fit(size))
        context.clip(to: Path(sheet))
        for i in layers.indices.reversed() where !layers[i].isMatte && layers[i].shows(f) {
            let l = layers[i]
            guard l.seesThrough else { paint(l, f, in: &context, posters); continue }
            guard i > 0, layers[i - 1].isMatte, layers[i - 1].shows(f) else { continue }
            var c = context
            c.clipToLayer { mask in self.paint(self.layers[i - 1], f, in: &mask, posters) }
            paint(l, f, in: &c, posters)
        }
    }

    private func paint(_ l: Layer, _ f: Double, in context: inout GraphicsContext, _ posters: [GraphicsContext.ResolvedImage]) {
        let seen = l.opacity.at(f)[0] / 100
        guard seen > 0 else { return }
        var c = context
        c.opacity *= seen
        c.concatenate(place(l, f))
        for g in l.groups.reversed() {
            let path = g.path(f, trim: l.trim)
            guard !path.isEmpty else { continue }
            var c = c
            c.concatenate(g.transform.at(f))
            if let n = l.poster {
                if posters.indices.contains(n) { Self.fill(path, with: posters[n], in: &c) } else { c.fill(path, with: .color(Theme.elevated)) }
                continue
            }
            for p in g.paints.reversed() {
                if let w = p.stroke { c.stroke(path, with: .color(p.colour(f)), style: StrokeStyle(lineWidth: w.at(f)[0], lineCap: p.cap, lineJoin: .round)) } else { c.fill(path, with: .color(p.colour(f))) }
            }
        }
    }

    private static func fill(_ path: Path, with image: GraphicsContext.ResolvedImage, in context: inout GraphicsContext) {
        let k = max(poster.width / image.size.width, poster.height / image.size.height), w = image.size.width * k, h = image.size.height * k
        var c = context
        c.clip(to: path)
        c.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    }

    // MARK: The film's parts

    private struct Layer {
        let index: Int
        let parent: Int?
        let from: Double, to: Double
        let isMatte: Bool
        /// Shown only where the layer above it in the list is.
        let seesThrough: Bool
        let poster: Int?
        let opacity: Track
        let transform: Move
        let groups: [Group]
        let trim: (start: Track, end: Track)?

        init(_ o: [String: Any]) {
            index = o["ind"] as? Int ?? 0; parent = o["parent"] as? Int
            from = number(o["ip"]) ?? 0; to = number(o["op"]) ?? 0
            isMatte = o["td"] as? Int == 1; seesThrough = o["tt"] as? Int == 1
            poster = (o["cl"] as? String)?.last?.wholeNumberValue
            let ks = o["ks"] as? [String: Any] ?? [:], shapes = o["shapes"] as? [[String: Any]] ?? []
            opacity = o["ty"] as? Int == 3 ? Track([0]) : Track(ks["o"], or: [100]); transform = Move(ks)
            groups = shapes.filter { $0["ty"] as? String == "gr" }.flatMap { Group.all($0) }
            trim = shapes.first { $0["ty"] as? String == "tm" }.map { (Track($0["s"], or: [0]), Track($0["e"], or: [100])) }
        }

        func shows(_ f: Double) -> Bool { f >= from && f < to }
    }

    private struct Group {
        let shapes: [Outline]
        let paints: [Paint]
        let transform: Move

        /// The groups inside one are its own, moved with it.
        static func all(_ o: [String: Any], in outer: [Move] = []) -> [Group] {
            let items = o["it"] as? [[String: Any]] ?? []
            func of(_ kinds: String...) -> [[String: Any]] { items.filter { kinds.contains($0["ty"] as? String ?? "") } }
            let move = Move(of("tr").first ?? [:], in: outer), own = of("sh", "rc").compactMap(Outline.init)
            return (own.isEmpty ? [] : [Group(shapes: own, paints: of("fl", "st").map(Paint.init), transform: move)]) + of("gr").flatMap { all($0, in: [move]) }
        }

        func path(_ f: Double, trim: (start: Track, end: Track)?) -> Path {
            var p = Path()
            for s in shapes { p.addPath(s.path(f)) }
            guard let trim else { return p }
            let a = trim.start.at(f)[0] / 100, b = trim.end.at(f)[0] / 100, lo = min(a, b), hi = max(a, b)
            return hi - lo < 0.0001 ? Path() : p.trimmedPath(from: lo, to: hi)
        }
    }

    private struct Paint {
        let tint: Track
        let opacity: Track
        let stroke: Track?
        let cap: CGLineCap

        init(_ o: [String: Any]) {
            tint = Track(o["c"], or: [0, 0, 0, 1]); opacity = Track(o["o"], or: [100])
            stroke = o["ty"] as? String == "st" ? Track(o["w"], or: [1]) : nil
            cap = o["lc"] as? Int == 2 ? .round : .butt
        }

        func colour(_ f: Double) -> Color {
            let c = tint.at(f)
            return Color(.sRGB, red: c[0], green: c[1], blue: c[2], opacity: opacity.at(f)[0] / 100)
        }
    }

    private enum Outline {
        case box(size: Track, at: Track, round: Track)
        case line(keys: [(at: Double, ease: Ease, points: Bezier)])

        init?(_ o: [String: Any]) {
            if o["ty"] as? String == "rc" { self = .box(size: Track(o["s"], or: [0, 0]), at: Track(o["p"], or: [0, 0]), round: Track(o["r"], or: [0])); return }
            guard let ks = o["ks"] as? [String: Any] else { return nil }
            if let one = ks["k"] as? [String: Any] { self = .line(keys: [(0, .even, Bezier(one))]); return }
            self = .line(keys: (ks["k"] as? [[String: Any]] ?? []).compactMap { k in ((k["s"] as? [[String: Any]])?.first).map { (number(k["t"]) ?? 0, Ease(k), Bezier($0)) } })
        }

        func path(_ f: Double) -> Path {
            switch self {
            case .box(let size, let at, let round):
                let s = size.at(f), p = at.at(f)
                return Path(roundedRect: CGRect(x: p[0] - s[0] / 2, y: p[1] - s[1] / 2, width: s[0], height: s[1]), cornerRadius: min(round.at(f)[0], s[0] / 2, s[1] / 2), style: .circular)
            case .line(let keys):
                guard let first = keys.first, let last = keys.last else { return Path() }
                guard f > first.at else { return first.points.path }
                guard f < last.at, let i = keys.lastIndex(where: { $0.at <= f }) else { return last.points.path }
                let a = keys[i], b = keys[i + 1]
                return a.points.mixed(b.points, a.ease.of((f - a.at) / (b.at - a.at), 0)).path
            }
        }
    }

    private struct Bezier {
        var points: [CGPoint], ins: [CGPoint], outs: [CGPoint]
        let closed: Bool

        init(_ o: [String: Any]) {
            func list(_ k: String) -> [CGPoint] { (o[k] as? [[Any]] ?? []).map { CGPoint(x: number($0[0]) ?? 0, y: number($0[1]) ?? 0) } }
            points = list("v"); ins = list("i"); outs = list("o"); closed = o["c"] as? Bool ?? false
        }

        func mixed(_ b: Bezier, _ t: Double) -> Bezier {
            func mix(_ x: [CGPoint], _ y: [CGPoint]) -> [CGPoint] { zip(x, y).map { CGPoint(x: $0.x + ($1.x - $0.x) * t, y: $0.y + ($1.y - $0.y) * t) } }
            var out = self
            (out.points, out.ins, out.outs) = (mix(points, b.points), mix(ins, b.ins), mix(outs, b.outs))
            return out
        }

        var path: Path {
            Path { p in
                guard let first = points.first else { return }
                p.move(to: first)
                for i in 1..<max(points.count + (closed ? 1 : 0), 1) {
                    let a = i - 1, b = i % points.count
                    p.addCurve(to: points[b], control1: CGPoint(x: points[a].x + outs[a].x, y: points[a].y + outs[a].y), control2: CGPoint(x: points[b].x + ins[b].x, y: points[b].y + ins[b].y))
                }
                if closed { p.closeSubpath() }
            }
        }
    }

    /// Turned, sized and moved about a point; `outer` first where it stands in another.
    private struct Move {
        private let turn: Track, size: Track, spot: Track, centre: Track
        private let outer: [Move]

        init(_ o: [String: Any], in outer: [Move] = []) {
            turn = Track(o["r"], or: [0]); size = Track(o["s"], or: [100, 100]); spot = Track(o["p"], or: [0, 0]); centre = Track(o["a"], or: [0, 0])
            self.outer = outer
        }

        func at(_ f: Double) -> CGAffineTransform {
            let a = centre.at(f), s = size.at(f), p = spot.at(f)
            let own = CGAffineTransform(translationX: -a[0], y: -a[1]).concatenating(.init(scaleX: s[0] / 100, y: s[1] / 100))
                .concatenating(.init(rotationAngle: turn.at(f)[0] * .pi / 180)).concatenating(.init(translationX: p[0], y: p[1]))
            return outer.reduce(own) { $0.concatenating($1.at(f)) }
        }
    }

    /// How a value goes from one key to the next.
    private struct Ease {
        private let x1: [Double], y1: [Double], x2: [Double], y2: [Double]
        static let even = Ease([:])

        init(_ key: [String: Any]) {
            func list(_ side: String, _ axis: String, _ other: Double) -> [Double] {
                let v = (key[side] as? [String: Any])?[axis]
                return (v as? [Any])?.compactMap(number) ?? number(v).map { [$0] } ?? [other]
            }
            x1 = list("o", "x", 0); y1 = list("o", "y", 0); x2 = list("i", "x", 1); y2 = list("i", "y", 1)
        }

        func of(_ t: Double, _ axis: Int) -> Double {
            func pick(_ l: [Double]) -> Double { l[min(axis, l.count - 1)] }
            let a = pick(x1), b = pick(y1), c = pick(x2), d = pick(y2)
            func curve(_ u: Double, _ p: Double, _ q: Double) -> Double { let v = 1 - u; return 3 * v * v * u * p + 3 * v * u * u * q + u * u * u }
            if a == b, c == d { return t }
            var lo = 0.0, hi = 1.0
            for _ in 0..<24 { let m = (lo + hi) / 2; if curve(m, a, c) < t { lo = m } else { hi = m } }
            return curve((lo + hi) / 2, b, d)
        }
    }

    /// A number, or several, over the film's time.
    private struct Track {
        private struct Key { var at: Double; var value: [Double]; var ease: Ease; var road: Road? }
        private let keys: [Key]

        private init(keys: [Key]) { self.keys = keys }
        init(_ one: [Double]) { keys = [Key(at: 0, value: one, ease: .even)] }

        init(_ o: Any?, or other: [Double]) {
            let k = (o as? [String: Any])?["k"]
            if let n = number(k) { self.init([n]); return }
            guard let list = k as? [[String: Any]] else { self.init((k as? [Any])?.compactMap(number) ?? other); return }
            var out = list.map { Key(at: number($0["t"]) ?? 0, value: ($0["s"] as? [Any])?.compactMap(number) ?? other, ease: Ease($0)) }
            for i in out.indices.dropLast() {
                guard let to = (list[i]["to"] as? [Any])?.compactMap(number), let ti = (list[i]["ti"] as? [Any])?.compactMap(number), to.contains(where: { $0 != 0 }) || ti.contains(where: { $0 != 0 }) else { continue }
                out[i].road = Road(from: out[i].value, out: to, in: ti, to: out[i + 1].value)
            }
            self.init(keys: out)
        }

        func at(_ f: Double) -> [Double] {
            guard f > keys[0].at else { return keys[0].value }
            guard f < keys[keys.count - 1].at, let i = keys.lastIndex(where: { $0.at <= f }) else { return keys[keys.count - 1].value }
            let a = keys[i], b = keys[i + 1], t = (f - a.at) / (b.at - a.at)
            if let road = a.road { return road.at(a.ease.of(t, 0)) }
            return a.value.indices.map { a.value[$0] + (b.value[$0] - a.value[$0]) * a.ease.of(t, $0) }
        }
    }

    /// A curve something goes along at an even pace, whatever its bends.
    private struct Road {
        private var points: [CGPoint] = []
        private var far: [Double] = [0]

        init(from a: [Double], out: [Double], in b: [Double], to c: [Double]) {
            func along(_ t: Double, _ i: Int) -> Double {
                let v = 1 - t
                return v * v * v * a[i] + 3 * v * v * t * (a[i] + out[i]) + 3 * v * t * t * (c[i] + b[i]) + t * t * t * c[i]
            }
            for n in 0...150 { let t = Double(n) / 150; points.append(CGPoint(x: along(t, 0), y: along(t, 1))) }
            for (p, q) in zip(points, points.dropFirst()) { far.append(far[far.count - 1] + hypot(q.x - p.x, q.y - p.y)) }
        }

        func at(_ share: Double) -> [Double] {
            let want = share * far[far.count - 1], i = min(max((far.firstIndex { $0 >= want } ?? far.count - 1) - 1, 0), far.count - 2)
            let step = far[i + 1] - far[i], t = step > 0 ? (want - far[i]) / step : 0
            return [points[i].x + (points[i + 1].x - points[i].x) * t, points[i].y + (points[i + 1].y - points[i].y) * t]
        }
    }
}

private func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
