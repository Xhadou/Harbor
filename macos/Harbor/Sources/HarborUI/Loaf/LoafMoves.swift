import HarborKit
import QuartzCore
import SwiftUI

// What moves while a film is on its way, for the Mac's views and the phone's. The window server moves it all by
// itself: the app is at its busiest just then, and whatever it drew frame by frame would stutter.

/// The cat in a view's layer: what it does, and where it goes on.
@MainActor
final class LoafActor {
    enum Act: Equatable { case still, loafing, riding(CFTimeInterval) }

    let figure: LoafFigure
    private(set) var coat: LoafCoat
    private var act = Act.still, playing: Act?, shown = false, counted = false

    init(coat: LoafCoat) {
        self.coat = coat
        figure = LoafFigure(coat: coat)
    }

    /// Out of the window its animations are dropped, and on a phone that was left.
    func seen(_ on: Bool) {
        shown = on
        playing = nil
        go()
    }

    func update(coat: LoafCoat, act: Act) {
        self.coat = coat
        figure.wear(coat, over: shown ? 0.9 : 0)
        self.act = act
        go()
    }

    private func go() {
        count(shown && act == .loafing)
        guard shown, playing != act else { return }
        switch act {
        case .still: figure.rest()
        case .loafing:
            guard let track = LoafClock.track else {
                // It lies there until its movements are worked out; the scene begins at rest anyway.
                Task { await LoafClock.prepare(); if act == .loafing { go() } }
                return
            }
            figure.play(track, began: LoafClock.began, again: true)
        case .riding(let at):
            let from = playing == .loafing ? LoafScene.loafing.pose(at: at - LoafClock.began) : .rest
            figure.play(LoafTrack(LoafScene.ride.taken(from: from)), began: at, again: false)
        }
        playing = act
    }

    private func count(_ on: Bool) {
        guard on != counted else { return }
        counted = on
        if on { LoafClock.came() } else { LoafClock.left() }
    }
}

/// One clock for every cat: a page that comes over another carries on where that one is.
@MainActor
enum LoafClock {
    private(set) static var track: LoafTrack?
    private(set) static var began = CACurrentMediaTime()
    private static var shown = 0, last = -Double.infinity

    static func prepare() async {
        if track == nil { track = await Task.detached(priority: .userInitiated) { LoafTrack.loafing }.value }
    }

    static func came() {
        let now = CACurrentMediaTime()
        if shown == 0, now - last > 1 { began = now }
        shown += 1
    }

    static func left() {
        shown -= 1
        last = CACurrentMediaTime()
    }
}

/// The loader opens into the film: the bar runs out to both sides as a line of light, parts, and takes the two halves
/// of the page along (docs/identity/v2/app.html).
@MainActor
enum LoafOpening {
    static let length = 1.65
    /// The line at the edge of each half.
    static let thin: CGFloat = 1
    /// The line is on its way out before it parts.
    private static let line = 0.42, parts = 0.2

    /// Slow to let go, quick through the middle, soft at the end.
    private static func glide(_ t: Double) -> Double { t < 0.42 ? 0.42 * pow(t / 0.42, 2.6) : 1 - 0.58 * pow((1 - t) / 0.58, 2.6) }

    /// Takes a half out of the window from `opens` on, or puts it back.
    static func part(_ layer: CALayer, opens: CFTimeInterval?, by way: CGFloat) {
        guard let opens else { layer.removeAnimation(forKey: "away"); return }
        let a = CAKeyframeAnimation(keyPath: "transform.translation.y")
        a.values = (0...80).map { way * glide(Double($0) / 80) }
        a.duration = length - parts
        hold(a, from: opens + parts, in: layer, "away")
    }

    /// Runs the line out from a `share` of its width.
    static func light(_ layer: CALayer, opens: CFTimeInterval?, share: CGFloat) {
        guard let opens else { layer.removeAllAnimations(); return }
        let wide = CABasicAnimation(keyPath: "transform.scale.x")
        wide.fromValue = share
        wide.toValue = 1
        wide.duration = line
        wide.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)
        hold(wide, from: opens, in: layer, "wide")
        let seen = CAKeyframeAnimation(keyPath: "opacity")
        seen.values = [0, 1, 1, 0.25]
        seen.keyTimes = [0, 0.08, 0.35, 0.75]
        seen.duration = length
        hold(seen, from: opens, in: layer, "seen")
    }

    /// Its first value before it, its last after it.
    private static func hold(_ a: CAAnimation, from: CFTimeInterval, in layer: CALayer, _ key: String) {
        a.beginTime = layer.convertTime(from, from: nil)
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        layer.add(a, forKey: key)
    }
}

/// The part of the bar that runs where there is nothing to count, back and forth for ever and on one clock.
@MainActor
final class RunningLight {
    let layer = CALayer()
    private var on = false, shown = false, size = CGSize.zero, width: CGFloat = 0

    init() { layer.backgroundColor = CGColor(gray: 1, alpha: 0.75) }

    func fit(_ size: CGSize) {
        self.size = size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = CGRect(x: 0, y: 0, width: size.width * 0.3, height: size.height)
        layer.cornerRadius = size.height / 2
        CATransaction.commit()
        go()
    }

    func seen(_ on: Bool) { shown = on; go() }
    func set(_ on: Bool) { self.on = on; go() }

    private func go() {
        guard on, shown, size.width > 0 else { layer.removeAnimation(forKey: "run"); return }
        guard layer.animation(forKey: "run") == nil || width != size.width else { return }
        width = size.width
        let a = CABasicAnimation(keyPath: "transform.translation.x"), seconds = 1.1, whole = seconds * 2
        a.fromValue = 0
        a.toValue = width * 0.7
        a.duration = seconds
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.beginTime = layer.convertTime((CACurrentMediaTime() / whole).rounded(.down) * whole, from: nil)
        layer.add(a, forKey: "run")
    }
}

/// The colour the cat takes from a film's picture.
@MainActor
enum FilmLight {
    private static var known: [String: LoafCoat] = [:]

    static func coat(_ art: String?) -> LoafCoat? { art.flatMap { known[$0] } }

    /// Read from the picture the page shows anyway, at the size it is shown.
    static func read(_ art: String, pixels: Int) async -> LoafCoat? {
        if let coat = known[art] { return coat }
        guard let picture = await ImageCache.shared.image(art, pixels: pixels), let coat = await Task.detached(operation: { sample(picture).map { LoafCoat(LoafLight(rgba: $0)) } }).value else { return nil }
        known[art] = coat
        return coat
    }

    nonisolated private static func sample(_ picture: CGImage) -> [UInt8]? {
        let (w, h) = LoafLight.sample
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { b in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? bytes : nil
    }
}

/// The one line under the cat.
struct LoafWords: View {
    /// The app's own word, in every language.
    static let loafing = "Loafing…"
    let text: String

    #if os(iOS)
    private static let font = Font.callout.weight(.medium).monospacedDigit()
    #else
    private static let font = Font.system(size: 16, weight: .medium).monospacedDigit()
    #endif

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Self.font).foregroundStyle(.white.opacity(0.85)).lineSpacing(3)
            .frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity).animation(Motion.quick, value: text)
    }
}
