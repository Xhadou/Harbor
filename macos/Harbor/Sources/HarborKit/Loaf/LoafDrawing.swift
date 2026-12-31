import CoreGraphics
import Foundation

/// One piece of the cat, or a group of them. Every pose gives the same tree, so whoever shows it can keep a layer for
/// each piece and only change what is different. Its paths are finished ones (`CGPath.drawn`), which nothing changes.
public struct LoafNode: @unchecked Sendable {
    public enum Paint: Sendable, Equatable {
        case fill(LoafPart)
        case stroke(LoafPart, CGFloat)
        /// Filled, with a line of the same colour around it.
        case both(LoafPart, CGFloat)
    }

    public var place = CGAffineTransform.identity
    public var opacity = 1.0
    /// Nil where this pose doesn't have the piece.
    public var path: CGPath?
    public var paint: Paint?
    /// What its children are cut to.
    public var clip: CGPath?
    public var children: [LoafNode] = []

    static func shape(_ path: CGPath?, _ paint: Paint, opacity: Double = 1) -> LoafNode { LoafNode(opacity: opacity, path: path, paint: paint) }
    static func group(_ place: CGAffineTransform = .identity, opacity: Double = 1, clip: CGPath? = nil, _ children: [LoafNode]) -> LoafNode {
        LoafNode(place: place, opacity: opacity, clip: clip, children: children)
    }
}

/// The cat that is a loaf (docs/identity/v2/rig.js, `side`): four real slices under one crust, a head that turns, and
/// a jointed tail. The tabby stripes are the baker's cuts.
public enum LoafDrawing {
    /// What the cat is drawn in, y downwards. It lies on the lower edge.
    public static let stage = CGRect(x: -10, y: 18, width: 500, height: 220)

    private static let floor: CGFloat = 236
    /// How much of a slice's cut face is seen.
    private static let depth: CGFloat = 17
    /// Where the loaf is scored, and where it comes apart; the last is its end.
    private static let edges: [CGFloat] = [0, 158, 201, 244, 300]
    private static func crest(_ x: CGFloat) -> CGFloat { 98 - 0.0028 * (x - 196) * (x - 196) }

    public static func nodes(_ pose: LoafPose) -> LoafNode {
        func p(_ c: LoafChannel) -> CGFloat { CGFloat(pose[c]) }
        let total = p(.g0) + p(.g1) + p(.g2), off = [0, p(.g0), p(.g0) + p(.g1), total].map { $0 - total / 2 }
        let gaps = [p(.g0), p(.g1), p(.g2)], lifts = [p(.l0), p(.l1), p(.l2), p(.l3)], tilts = [p(.r0), p(.r1), p(.r2), p(.r3)], cuts = [p(.s0), p(.s1), p(.s2)]

        let slices = (0..<4).map { i in
            let pivot = i == 0 ? 135 : (edges[i] + edges[i + 1]) / 2 - 8
            let open = i < 3 && (gaps[i] > 0.3 || abs(tilts[i] - tilts[i + 1]) > 0.4)
            return LoafNode.group(.move(off[i], -lifts[i]).turned(tilts[i], about: pivot, floor), faces[i].map { var n = $0; n.opacity = open ? 1 : 0; return n } + crusts[i] + [score(i, cuts, gaps)])
        }
        // A score lies across the seam, so it is drawn again over the slice to its right while shut.
        let seams = (0..<3).map { i in
            LoafNode.group(.move(off[i], -lifts[i]), opacity: gaps[i] < 1.5 && abs(lifts[i] - lifts[i + 1]) < 2 ? 1 : 0, [score(i, cuts, gaps)])
        }
        let hx = 316 + off[3] + p(.hx), lift = abs(p(.hr)) * 0.95
        func headPlace(_ x: CGFloat) -> CGAffineTransform { .move(x, floor + p(.hy) - lift).turned(p(.hr)).scaled(1.42, 1.42).moved(-50, -85) }
        let left = paw(CGPoint(x: hx + 14 + p(.plx), y: floor - 9 + p(.ply)), from: CGPoint(x: hx - 14, y: floor - 16), out: p(.pl) > 0.02)
        let right = paw(CGPoint(x: hx + 24 + p(.prx), y: floor - 9 + p(.pry)), from: CGPoint(x: hx + 6, y: floor - 14), out: p(.pr) > 0.02)
        let body = CGAffineTransform.move(236, floor - p(.y)).scaled(1 + p(.sq) * 0.55, 1 - p(.sq)).moved(-236, -floor)
        return .group(.move(6, 0), [
            .group(body, tail(pose, from: CGPoint(x: 114 + off[0], y: floor - 13 - p(.l0))) + slices + seams + [
                chest.at(.move(300 + off[3] + p(.hx) * 0.5, 0)),
                .group(headPlace(hx - 5), opacity: 0.5, [.shape(headShape, .fill(.crust))]),
            ] + left + right + [.group(headPlace(hx), head(pose))]),
            crumbs(pose[.crumbs]),
        ])
    }

    // MARK: The loaf

    /// The cut face of each slice: crust, crumb and holes. It doesn't change, so it is drawn once.
    private static let faces: [[LoafNode]] = (0..<4).map { i in
        guard i < 3 else { return [] }
        let b = edges[i + 1], h = crest(b), d = depth, f = floor
        let whole = CGPath.drawn {
            $0.move(b - d + 3, f)
            $0.quad(b - d, f, b - d, f - 5)
            $0.curve(b - d, f - h * 0.66, b - d * 0.8, f - h, b, f - h)
            $0.curve(b + d * 0.8, f - h, b + d, f - h * 0.66, b + d, f - 8)
            $0.quad(b + d, f - 3, b + d - 4, f - 3)
            $0.closeSubpath()
        }
        var smaller = CGAffineTransform.move(b, f - h * 0.47).scaled(0.8, 0.86).moved(-b, -(f - h * 0.5))
        let holes = CGPath.drawn { p in
            for (x, y, r) in [(-3.0, -18.0, 2.6), (4, 2, 2), (-4, 20, 2.2)] { p.addEllipse(in: CGRect(x: b + x - r * 0.7, y: f - h * 0.5 + y - r, width: r * 1.4, height: r * 2)) }
        }
        return [.shape(whole, .fill(.crust)), .shape(whole.copy(using: &smaller), .fill(.crumb)), .shape(holes, .fill(.hole))]
    }

    /// The crust over each slice, darker on top. A hairline of the same colour closes the seam between two at rest.
    private static let crusts: [[LoafNode]] = (0..<4).map { i in
        let right = edges[i + 1], h = crest(right), d = depth, f = floor
        // The crest is a parabola, which one quadratic curve follows exactly.
        func along(_ p: CGMutablePath, _ from: CGFloat, _ to: CGFloat) {
            let m = (from + to) / 2
            p.quad(m, f - (2 * crest(m) - (crest(from) + crest(to)) / 2), to, f - crest(to))
        }
        let shell = CGPath.drawn { p in
            if i == 0 {
                p.move(right - d, f)
                p.line(124, f)
                p.quad(100, f, 100, f - 24)
                p.curve(100, f - 68, right - 34, f - h + 7.2, right, f - h)
            } else {
                let left = edges[i], hl = crest(left)
                p.move(left - d, f)
                p.curve(left - d, f - hl * 0.66, left - d * 0.8, f - hl, left, f - hl)
                along(p, left, right)
            }
            p.curve(right - d * 0.8, f - h, right - d, f - h * 0.66, right - d, f)
            p.closeSubpath()
        }
        let top = CGPath.drawn { p in
            if i == 0 {
                p.move(104, f - 52)
                p.curve(112, f - 78, right - 30, f - h + 6, right, f - h)
                p.curve(right - 8, f - h, right - 12, f - h * 0.92, right - 14, f - h * 0.8)
                p.curve(132, f - h * 0.76, 116, f - 60, 104, f - 52)
            } else {
                let left = edges[i], hl = crest(left), mid = (left + right) / 2
                p.move(left - 14, f - hl * 0.8)
                p.curve(left - 12, f - hl * 0.92, left - 8, f - hl, left, f - hl)
                along(p, left, right)
                p.curve(right - 8, f - h, right - 12, f - h * 0.92, right - 14, f - h * 0.8)
                p.quad(mid - 14, f - crest(mid) * 0.8, left - 14, f - hl * 0.8)
            }
            p.closeSubpath()
        }
        return [.shape(shell, .both(.body, 0.7)), .shape(top, .both(.bake, 0.7))]
    }

    /// The score belongs to the crust of the slice on its left and widens into the gap.
    private static func score(_ i: Int, _ cuts: [CGFloat], _ gaps: [CGFloat]) -> LoafNode {
        guard i < 3 else { return .shape(nil, .fill(.crumb)) }
        let s = cuts[i], open = held(1 - gaps[i] / 7), b = edges[i + 1], h = crest(b)
        guard s >= 0.02, open >= 0.02 else { return .shape(nil, .fill(.crumb)) }
        return .shape(cut(b - 1, floor - h * 0.95, b - 1 - 18 * s, floor - h * (0.95 - 0.51 * s), 7.5 * open * sqrt(s)), .fill(.crumb))
    }

    /// A baker's score: a leaf-shaped opening from one point to another, `wide` at its middle.
    private static func cut(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ wide: CGFloat) -> CGPath {
        let mx = (x1 + x2) / 2, my = (y1 + y2) / 2, l = max(hypot(x2 - x1, y2 - y1), 0.001), nx = -(y2 - y1) / l * wide, ny = (x2 - x1) / l * wide
        return .drawn {
            $0.move(x1, y1)
            $0.quad(mx + nx, my + ny, x2, y2)
            $0.quad(mx - nx, my - ny, x1, y1)
            $0.closeSubpath()
        }
    }

    /// The chest fills the space under a lifted chin.
    private static let chest = LoafNode.shape(.drawn {
        $0.move(-30, floor)
        $0.line(-30, floor - 44)
        $0.line(26, floor - 44)
        $0.quad(48, floor - 40, 50, floor - 16)
        $0.quad(50, floor, 34, floor)
        $0.closeSubpath()
    }, .fill(.body))

    private static func tail(_ pose: LoafPose, from root: CGPoint) -> [LoafNode] {
        var a = 178 - pose[.ta] * 48, points = [root]
        for i in 0..<9 {
            let last = points[i]
            points.append(CGPoint(x: last.x + cos(a * .pi / 180) * 10.5, y: last.y - sin(a * .pi / 180) * 10.5))
            a -= 3 + pose[.tc] * 22 + sin(pose[.tw] - Double(i) * 0.6) * 7
        }
        func smooth(_ list: ArraySlice<CGPoint>) -> CGPath {
            let list = Array(list)
            return .drawn { p in
                p.move(to: list[0])
                for i in 1..<list.count - 1 { p.quad(list[i].x, list[i].y, (list[i].x + list[i + 1].x) / 2, (list[i].y + list[i + 1].y) / 2) }
                p.addLine(to: list[list.count - 1])
            }
        }
        return [.shape(smooth(points[...]), .stroke(.body, 17)), .shape(smooth(points.suffix(4)), .stroke(.bake, 17))]
    }

    nonisolated(unsafe) private static let pad = CGPath(roundedRect: CGRect(x: -15, y: -10, width: 30, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil)
    nonisolated(unsafe) private static let toes = CGPath.drawn { p in
        for x in [-3.5, 4.5] { p.move(x, 9.5); p.line(x, 4.5) }
    }

    private static func paw(_ at: CGPoint, from: CGPoint, out: Bool) -> [LoafNode] {
        let arm = CGPath.drawn {
            $0.move(to: from)
            $0.quad(from.x + (at.x - from.x) * 0.45, min(from.y, at.y) - 1, at.x, at.y)
        }
        return [
            .shape(out ? arm : nil, .stroke(.bake, 19)),
            .group(.move(at.x, at.y), opacity: out ? 1 : 0, [.shape(pad, .fill(.crumb)), .shape(toes, .stroke(.crust, 2.2))]),
        ]
    }

    private static let spots: [(x: CGFloat, vx: CGFloat, vy: CGFloat, r: CGFloat)] = [
        (150, -90, 150, 3), (176, 60, 190, 2.4), (214, -50, 210, 2.6), (226, 90, 160, 2), (262, 40, 200, 3), (128, -130, 110, 2.2),
    ]

    /// What falls as the loaf closes; `t` is how far, 0 to 1.
    private static func crumbs(_ t: Double) -> LoafNode {
        guard t > 0, t < 1 else { return .group(.identity, [.shape(nil, .fill(.bake)), .shape(nil, .fill(.crumb))]) }
        func every(_ odd: Int) -> CGPath {
            .drawn { p in
                for (i, s) in spots.enumerated() where i % 2 == odd {
                    let time = CGFloat(t) * 0.95, x = s.x + s.vx * time, y = min(floor - s.r, floor - 20 - s.vy * time + 420 * time * time)
                    p.addRoundedRect(in: CGRect(x: x - s.r, y: y - s.r, width: s.r * 2, height: s.r * 2), cornerWidth: s.r * 0.6, cornerHeight: s.r * 0.6,
                                     transform: CGAffineTransform.identity.turned(CGFloat(t) * 300 + CGFloat(i) * 40, about: x, y))
                }
            }
        }
        return .group(opacity: min(1, (1 - t) * 5), [.shape(every(0), .fill(.bake)), .shape(every(1), .fill(.crumb))])
    }

    // MARK: The head, on a grid of 100 by 100

    nonisolated(unsafe) private static let headShape = CGPath.drawn {
        $0.move(19, 85)
        $0.quad(5, 85, 5, 70)
        $0.curve(5, 55, 8.5, 45, 16, 36.5)
        $0.curve(24, 27, 36, 21.5, 50, 21.5)
        $0.curve(64, 21.5, 76, 27, 84, 36.5)
        $0.curve(91.5, 45, 95, 55, 95, 70)
        $0.quad(95, 85, 81, 85)
        $0.closeSubpath()
    }
    nonisolated(unsafe) private static let cap = CGPath.drawn {
        $0.move(10.5, 45.5)
        $0.curve(12, 42, 14, 39, 16, 36.5)
        $0.curve(24, 27, 36, 21.5, 50, 21.5)
        $0.curve(64, 21.5, 76, 27, 84, 36.5)
        $0.curve(86, 39, 88, 42, 89.5, 45.5)
        $0.curve(80, 39, 66, 36.5, 50, 36.5)
        $0.curve(34, 36.5, 20, 39, 10.5, 45.5)
        $0.closeSubpath()
    }
    private static let ear: [LoafNode] = [
        .shape(.drawn {
            $0.move(17, 43)
            $0.line(17.6, 16.5)
            $0.quad(18.8, 9.5, 25, 13.3)
            $0.line(43, 25.5)
            $0.quad(34, 46, 17, 43)
            $0.closeSubpath()
        }, .fill(.bake)),
        .shape(.drawn {
            $0.move(20.5, 33)
            $0.line(22.3, 20.5)
            $0.quad(22.8, 18, 25, 19.3)
            $0.line(33.5, 25.3)
            $0.quad(26, 28, 20.5, 33)
            $0.closeSubpath()
        }, .fill(.crust)),
    ]
    nonisolated(unsafe) private static let nose = CGPath.drawn {
        $0.move(46, 63.5)
        $0.quad(50, 61.7, 54, 63.5)
        $0.quad(54.4, 66.9, 50, 69.1)
        $0.quad(45.6, 66.9, 46, 63.5)
        $0.closeSubpath()
    }
    nonisolated(unsafe) private static let shut = CGPath.drawn { $0.move(-7, 1); $0.curve(-4.2, 7.2, 4.2, 7.2, 7, 1) }
    nonisolated(unsafe) private static let happy = CGPath.drawn { $0.move(-7, 3); $0.curve(-4.5, -5, 4.5, -5, 7, 3) }

    private static func head(_ pose: LoafPose) -> [LoafNode] {
        let yaw = CGFloat(pose[.yaw]) * .pi / 180, down = CGFloat(pose[.pitch]) * 7
        // Where something at an angle on the round head is seen, and how squarely.
        func on(_ degrees: CGFloat) -> (x: CGFloat, facing: CGFloat) { let a = yaw + degrees * .pi / 180; return (50 + 47 * sin(a), cos(a)) }

        let marks = CGPath.drawn { p in
            for degrees in [-15.0, 0, 15] as [CGFloat] {
                let (x, k) = on(degrees * 1.05)
                if k >= 0.1 { p.addPath(cut(x + 3 * k, 25.5 + abs(degrees) * 0.06, x - 3 * k, 43 + down * 0.5, 5 * held(k * 1.1))) }
            }
        }
        let mid = on(0), open = CGFloat(pose[.yawn])
        func oval(_ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath? { open > 0.04 ? CGPath(ellipseIn: CGRect(x: 50 - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil) : nil }
        let muzzle = LoafNode.group(.move(mid.x, down * 1.25 - open * 4 + 65).scaled(max(0.001, held(mid.facing * 1.1)), 1).moved(-50, -65), opacity: mid.facing > 0.05 ? 1 : 0, [
            .shape(oval(70 + open * 4, 5 + open * 5, open * 11), .fill(.ink)), .shape(oval(72 + open * 8, open * 6, open * 5), .fill(.tongue)), .shape(nose, .fill(.ink)),
        ])
        let eyes = [-28.0, 28].map { degrees in
            let (x, k) = on(degrees)
            return LoafNode.group(.move(x, 59 + down).scaled(max(0.001, held(k * 1.12)), 1), opacity: k < 0.12 ? 0 : 1, eye(pose))
        }
        let back = cos(yaw) < 0, shift = -sin(yaw) * 3
        func earAt(_ turn: Double) -> LoafNode {
            .group(CGAffineTransform.move(28, 33).turned(CGFloat(turn)).moved(-28, -33), [ear[0], { var n = ear[1]; n.opacity = back ? 0 : 1; return n }()])
        }
        return [
            .group(.move(shift, 0), [earAt(pose[.earL])]),
            .group(CGAffineTransform.move(100, 0).scaled(-1, 1).moved(-shift, 0), [earAt(pose[.earR])]),
            .shape(headShape, .fill(.body)), .shape(cap, .fill(.bake)),
            .group(clip: headShape, [.shape(marks, .fill(.crumb)), muzzle] + eyes),
        ]
    }

    /// An eye: a line where it is closed or smiling, else what the lid leaves of it, and the light in it.
    private static func eye(_ pose: LoafPose) -> [LoafNode] {
        let lid = held(CGFloat(pose[.lid])), line: CGPath? = pose[.happy] > 0.5 ? happy : lid > 0.86 ? shut : nil
        let ry: CGFloat = 8.8, rx: CGFloat = 7, top = -ry + 2 * ry * lid
        var seen: CGPath?
        if line == nil {
            // Its line of 2.8 goes around it, so what is filled is that much smaller.
            if lid < 0.08 { seen = CGPath(ellipseIn: CGRect(x: 1.4 - rx, y: 1.4 - ry, width: 2 * rx - 2.8, height: 2 * ry - 2.8), transform: nil) } else {
                let half = rx * sqrt(max(0, 1 - (top / ry) * (top / ry))) - 1, y = top + 1, wide = max(rx - 1, half), tall = ry - 1, s = min(1, half / wide)
                let middle = y + (lid > 0.5 ? -1 : 1) * tall * sqrt(1 - s * s), sine = (y - middle) / tall
                seen = .drawn {
                    $0.move(-half, y)
                    $0.addArc(center: .zero, radius: 1, startAngle: atan2(sine, -s), endAngle: atan2(sine, s), clockwise: true, transform: CGAffineTransform.move(0, middle).scaled(wide, tall))
                    $0.quad(0, top - 0.6, -half, y)
                    $0.closeSubpath()
                }
            }
        }
        let light = max(-3.4, top + 3.4)
        return [
            .shape(line, .stroke(.ink, 4.6)), .shape(seen, .both(.ink, 2.8)),
            .shape(seen != nil && lid < 0.66 ? CGPath(ellipseIn: CGRect(x: 0.3, y: light - 2, width: 4, height: 4), transform: nil) : nil, .fill(.crumb)),
        ]
    }

    private static func held(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }
}

private extension LoafNode {
    func at(_ place: CGAffineTransform) -> LoafNode { var n = self; n.place = place; return n }
}

// Each step stands before the ones already there, as in a list of SVG transforms.
private extension CGAffineTransform {
    static func move(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform { CGAffineTransform(translationX: x, y: y) }
    func moved(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform { translatedBy(x: x, y: y) }
    func scaled(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform { scaledBy(x: x, y: y) }
    func turned(_ degrees: CGFloat, about x: CGFloat = 0, _ y: CGFloat = 0) -> CGAffineTransform { translatedBy(x: x, y: y).rotated(by: degrees * .pi / 180).translatedBy(x: -x, y: -y) }
}

private extension CGPath {
    static func drawn(_ draw: (CGMutablePath) -> Void) -> CGPath {
        let p = CGMutablePath()
        draw(p)
        return p.copy() ?? p
    }
}

private extension CGMutablePath {
    func move(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
    func quad(_ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) { addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy)) }
    func curve(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
    }
}
