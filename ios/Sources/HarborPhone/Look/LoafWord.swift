import CoreGraphics
import Foundation

/// The name as it comes about when the app starts: a bun runs out to a loaf, its slices become the letters, the o
/// gets its ears, and two baker's cuts open like eyes. What `pose` in docs/identity/v2/phone-launch/opening.js does,
/// on its grid: 336 wide, the baseline at 0.
enum LoafWord {
    static let wide = 336.0
    /// From here on the word stands still.
    static let stands = 2.0

    struct Pose {
        var letters: [[CGPoint]]
        var ears: [[CGPoint]]
        var cuts: [Cut]
    }
    /// One leaf-shaped cut from one end to the other, and how wide it is open.
    struct Cut { var from: CGPoint, to: CGPoint, open: Double }

    private static let side = 32
    private static let lean = [-5, -2.5, 2.5, 6.0]
    private static let roots = [CGPoint(x: 104, y: -58), CGPoint(x: 150, y: -58)]
    private static let ends = [(CGPoint(x: 138, y: -58), CGPoint(x: 117, y: -13)), (CGPoint(x: 232, y: -58), CGPoint(x: 211, y: -13))]

    /// The same points four times over: as the bun, the loaf and the word; then the ears.
    private static let shapes: (bun: [[CGPoint]], loaf: [[CGPoint]], word: [[CGPoint]], ears: [[CGPoint]]) = {
        let all = written.split(separator: "\n").map { line in
            let v = line.split(separator: " ").compactMap { Double($0) }
            return stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0] / 100, y: v[$0 + 1] / 100) }
        }
        return (Array(all[0..<4]), Array(all[4..<8]), Array(all[8..<12]), Array(all[12..<14]))
    }()

    static func pose(at t: Double) -> Pose {
        let stretch = 0.3, slice = 0.66, ears = 1.08, eyes = 1.3, twitch = 1.62
        // The bun gathers itself, then runs out to both sides. What it gains in width it loses in height, and gets back.
        let gather = soft(span(t, 0.08, stretch)) * (1 - soft(span(t, stretch, stretch + 0.14)))
        let wide = mix(gather * 0.08, 1, spring(t - stretch, 1.75, 0.62))
        let high = 1 - gather * 0.24 - bump(span(t, stretch, stretch + 0.34)) * 0.15 + soft(span(t, stretch + 0.1, slice)) * 0.11
        func since(_ i: Int) -> Double { t - slice - Double(i) * 0.055 }
        func hop(_ i: Int) -> Double { -bump(span(since(i), 0, 0.36)) * 9 }

        let letters = shapes.word.indices.map { i in
            let bun = shapes.bun[i], loaf = shapes.loaf[i], word = shapes.word[i], k = spring(since(i), 1.9, 0.56)
            let turn = Turn(lean[i] * bump(span(since(i), 0, 0.42)), about: CGPoint(x: (word[0].x + word[side].x) / 2, y: 0), down: hop(i))
            return word.indices.map { j in
                turn(CGPoint(x: mix(mix(bun[j].x, loaf[j].x, wide), word[j].x, k), y: mix(mix(bun[j].y, loaf[j].y, wide) * high, word[j].y, k)))
            }
        }
        let tips = shapes.ears.indices.map { i in
            let k = spring(t - ears - Double(i) * 0.07, 2.5, 0.42), flick = i == 1 ? sin(2 * .pi * span(t, twitch, twitch + 0.22)) * 9 : 0
            let turn = Turn((1 - k) * (i == 1 ? -26 : 26) + flick, about: roots[i], down: hop(1), x: mix(0.2, 1, min(1, k * 1.6)) * max(1, k), y: max(0.001, k))
            return shapes.ears[i].map { turn($0) }
        }
        // The cuts are drawn from the top, then open.
        let cuts = ends.enumerated().map { i, e in
            let late = Double(i) * 0.05, u = 1 - pow(1 - span(t, eyes - 0.14 + late, eyes + 0.1 + late), 3)
            return Cut(from: e.0, to: CGPoint(x: mix(e.0.x, e.1.x, u), y: mix(e.0.y, e.1.y, u)), open: u * (1.2 + 12.8 * max(0, spring(t - eyes - late, 1.9, 0.5))))
        }
        return Pose(letters: letters, ears: tips, cuts: cuts)
    }

    private struct Turn {
        let c: Double, s: Double, about: CGPoint, down: Double, x: Double, y: Double
        init(_ degrees: Double, about: CGPoint, down: Double, x: Double = 1, y: Double = 1) {
            let r = degrees * .pi / 180
            c = cos(r); s = sin(r); self.about = about; self.down = down; self.x = x; self.y = y
        }
        func callAsFunction(_ p: CGPoint) -> CGPoint {
            let X = (p.x - about.x) * x, Y = (p.y - about.y) * y
            return CGPoint(x: about.x + X * c - Y * s, y: about.y + X * s + Y * c + down)
        }
    }

    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private static func span(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    private static func soft(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    private static func bump(_ x: Double) -> Double { sin(.pi * x) }
    /// From 0 to 1: `swings` a second, damped by `z` (1: none over).
    private static func spring(_ t: Double, _ swings: Double, _ z: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * .pi * swings, d = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(d * t) + z * w / d * sin(d * t))
    }
}

extension LoafWord.Pose {
    /// Every pose gives paths of the same build, so that one can turn into the next.
    func body(_ place: CGAffineTransform) -> CGPath {
        let p = CGMutablePath()
        for s in letters + ears { p.addLines(between: s, transform: place); p.closeSubpath() }
        return p
    }

    func cuts(_ place: CGAffineTransform) -> CGPath {
        let p = CGMutablePath()
        for c in cuts {
            let along = CGVector(dx: c.to.x - c.from.x, dy: c.to.y - c.from.y), long = max(hypot(along.dx, along.dy), 0.001)
            let out = CGVector(dx: -along.dy / long * c.open, dy: along.dx / long * c.open), mid = CGPoint(x: (c.from.x + c.to.x) / 2, y: (c.from.y + c.to.y) / 2)
            p.move(to: c.from, transform: place)
            p.addQuadCurve(to: c.to, control: CGPoint(x: mid.x + out.dx, y: mid.y + out.dy), transform: place)
            p.addQuadCurve(to: c.from, control: CGPoint(x: mid.x - out.dx, y: mid.y - out.dy), transform: place)
            p.closeSubpath()
        }
        return p
    }
}
