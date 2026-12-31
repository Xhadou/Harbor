import HarborKit
import QuartzCore
import SwiftUI

/// The cat, lying on the lower edge of its place (500 by 220). The window server moves it, so it goes on evenly
/// while the app is at its busiest.
struct LoafCat: NSViewRepresentable {
    static let shape = LoafDrawing.stage.width / LoafDrawing.stage.height

    let coat: LoafCoat
    let moves: Bool
    /// When the film came: from then on it rides up with the upper half.
    var opens: CFTimeInterval?

    func makeNSView(context: Context) -> Place { Place(coat: coat) }
    func updateNSView(_ v: Place, context: Context) { v.update(coat: coat, act: opens.map { .riding($0) } ?? (moves ? .loafing : .still)) }
    static func dismantleNSView(_ v: Place, coordinator: ()) { v.update(coat: v.coat, act: .still) }

    enum Act: Equatable { case still, loafing, riding(CFTimeInterval) }

    final class Place: NSView {
        private let figure: LoafFigure
        private(set) var coat: LoafCoat
        private var act = Act.still, playing: Act?, counted = false

        init(coat: LoafCoat) {
            self.coat = coat
            figure = LoafFigure(coat: coat)
            super.init(frame: .zero)
            wantsLayer = true
            clipsToBounds = false
            layer?.addSublayer(figure.layer)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() { super.layout(); fit() }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
        private func fit() { figure.fit(bounds.size, up: true, scale: window?.backingScaleFactor ?? 2) }

        /// Out of the window its animations are dropped.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            playing = nil
            go()
        }

        func update(coat: LoafCoat, act: Act) {
            self.coat = coat
            figure.wear(coat, over: window == nil ? 0 : 0.9)
            self.act = act
            go()
        }

        private func go() {
            count(window != nil && act == .loafing)
            guard window != nil, playing != act else { return }
            switch act {
            case .still: figure.rest()
            case .loafing:
                guard let track = LoafClock.track else {
                    // It lies there until its movements are worked out; the scene begins at rest anyway.
                    Task { await LoafClock.prepare(); if self.act == .loafing { self.go() } }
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
