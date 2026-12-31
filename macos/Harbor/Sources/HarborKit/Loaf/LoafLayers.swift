import CoreGraphics
import Foundation
import QuartzCore

/// A scene worked out for Core Animation: what changes about each piece of the cat, and when. The window server then
/// plays it by itself, however busy the app is.
public struct LoafTrack: @unchecked Sendable {
    /// Values that hold until the next one comes, and the share of the scene at which each does.
    struct Run {
        let times: [NSNumber]
        let values: [Any]
    }
    struct Piece { let place, opacity, path: Run? }

    let length: Double
    /// The pieces' first looks, and what changes from there, in the order of the tree.
    let first: LoafNode
    let pieces: [Piece]

    public static let loafing = LoafTrack(.loafing)

    public init(_ scene: LoafScene) {
        let frames = scene.poses.map { LoafDrawing.nodes($0).flat }
        func run<V>(_ value: (LoafNode) -> V, _ same: (V, V) -> Bool, _ boxed: (V) -> Any, _ i: Int) -> Run? {
            var times: [NSNumber] = [], values: [Any] = [], last: V?
            for (n, frame) in frames.enumerated() {
                let v = value(frame[i])
                if let last, same(last, v) { continue }
                last = v
                times.append(NSNumber(value: Double(n) / Double(frames.count)))
                values.append(boxed(v))
            }
            return values.count > 1 ? Run(times: times + [1], values: values) : nil
        }
        length = scene.length
        first = LoafDrawing.nodes(scene.poses[0])
        pieces = frames[0].indices.map { i in
            Piece(place: run(\.place, ==, { NSValue(caTransform3D: CATransform3DMakeAffineTransform($0)) }, i),
                  opacity: run(\.opacity, ==, { NSNumber(value: $0) }, i),
                  path: run(\.path, { $0 === $1 || $0 == $1 }, { $0 ?? LoafFigure.nothing }, i))
        }
    }
}

/// The cat as layers, one for each piece. Whoever shows it gives `layer` a place and a size.
@MainActor
public final class LoafFigure {
    public let layer = CALayer()
    private let pieces: [(layer: CALayer, paint: LoafNode.Paint?)]
    private var coat: LoafCoat

    nonisolated(unsafe) static let nothing: CGPath = CGMutablePath()

    public init(coat: LoafCoat) {
        self.coat = coat
        var all: [(CALayer, LoafNode.Paint?)] = []
        func grow(_ node: LoafNode) -> CALayer {
            let l = node.paint == nil ? CALayer() : CAShapeLayer()
            l.anchorPoint = .zero
            if let shape = l as? CAShapeLayer {
                shape.fillColor = nil
                shape.lineCap = .round
                shape.lineJoin = .round
                switch node.paint { case .stroke(_, let w), .both(_, let w): shape.lineWidth = w; default: break }
            }
            all.append((l, node.paint))
            if let clip = node.clip {
                let mask = CAShapeLayer()
                mask.anchorPoint = .zero
                mask.path = clip
                l.mask = mask
            }
            for child in node.children { l.addSublayer(grow(child)) }
            return l
        }
        let root = grow(LoafDrawing.nodes(.rest))
        pieces = all
        layer.anchorPoint = .zero
        layer.addSublayer(root)
        quietly {
            stand(.rest)
            dye()
        }
    }

    /// Fits the cat's stage into a box from 0, 0. `up`: the box counts from its lower edge, as on the Mac.
    public func fit(_ size: CGSize, up: Bool, scale: CGFloat) {
        let stage = LoafDrawing.stage, s = size.width / stage.width
        quietly {
            layer.setAffineTransform(CGAffineTransform(a: s, b: 0, c: 0, d: up ? -s : s, tx: -stage.minX * s, ty: up ? stage.maxY * s : -stage.minY * s))
            for p in pieces { p.layer.contentsScale = scale; p.layer.mask?.contentsScale = scale }
        }
    }

    /// Stays in one pose.
    public func rest(_ pose: LoafPose = .rest) {
        quietly { stop(); stand(pose) }
    }

    /// Plays a scene that began at `began` (`CACurrentMediaTime`): over and over, or once and stays at its end.
    public func play(_ track: LoafTrack, began: CFTimeInterval, again: Bool) {
        quietly {
            stop()
            for (piece, look) in zip(pieces, track.first.flat) { set(piece.layer, look) }
            for (piece, moves) in zip(pieces, track.pieces) {
                for (key, run) in [("transform", moves.place), ("opacity", moves.opacity), ("path", moves.path)] {
                    guard let run else { continue }
                    let a = CAKeyframeAnimation(keyPath: key)
                    a.calculationMode = .discrete
                    a.keyTimes = run.times
                    a.values = run.values
                    a.duration = track.length
                    a.beginTime = piece.layer.convertTime(began, from: nil)
                    if again { a.repeatCount = .infinity } else { a.fillMode = .both; a.isRemovedOnCompletion = false }
                    piece.layer.add(a, forKey: key)
                }
            }
        }
    }

    public func wear(_ coat: LoafCoat, over seconds: Double) {
        guard coat != self.coat else { return }
        self.coat = coat
        guard seconds > 0 else { return quietly { dye() } }
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        dye()
        CATransaction.commit()
    }

    private func dye() {
        for (l, paint) in pieces {
            guard let shape = l as? CAShapeLayer, let paint else { continue }
            switch paint {
            case .fill(let part): shape.fillColor = coat[part].cg
            case .stroke(let part, _): shape.strokeColor = coat[part].cg
            case .both(let part, _): shape.fillColor = coat[part].cg; shape.strokeColor = coat[part].cg
            }
        }
    }

    private func stand(_ pose: LoafPose) { for (piece, look) in zip(pieces, LoafDrawing.nodes(pose).flat) { set(piece.layer, look) } }

    private func set(_ l: CALayer, _ look: LoafNode) {
        l.setAffineTransform(look.place)
        l.opacity = Float(look.opacity)
        (l as? CAShapeLayer)?.path = look.path
    }

    private func stop() { for p in pieces { for key in ["transform", "opacity", "path"] { p.layer.removeAnimation(forKey: key) } } }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

private extension LoafNode {
    /// This one and all in it, each before its children.
    var flat: [LoafNode] { [self] + children.flatMap(\.flat) }
}

private extension LoafColour {
    var cg: CGColor { let c = rgb; return CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1) }
}
