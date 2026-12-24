import AppKit
import AVFoundation
import HarborKit
import SwiftUI

/// Plays `ProfileEntry` over the whole window (profile-entry-stage.tsx): the light, and over it a copy
/// of the profile's picture that travels to the middle and grows into the light.
struct EntryStage: NSViewRepresentable {
    func makeNSView(context: Context) -> EntryStageView { EntryStageView() }
    func updateNSView(_ view: EntryStageView, context: Context) {}
}

@MainActor
final class EntryStageView: NSView {
    private(set) static weak var shown: EntryStageView?
    private var covering = false
    private var running: Task<Void, Never>?
    private var layers: [CALayer] = []

    /// The ring round a picture on "Who's watching?", which the copy carries.
    static let ring = 3.0
    /// The picture's size when it has no place on screen to start from.
    private static let loose = 104.0
    private static let disc = 512.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() { if window != nil { Self.shown = self } }
    /// Nothing under it can be pressed until the app is there.
    override func hitTest(_ point: NSPoint) -> NSView? { covering ? self : nil }
    override func mouseDown(with event: NSEvent) {}

    /// `from`: where the profile's picture is, from the window's top left. `commit` makes the change, while the window is black.
    func play(_ entry: ProfileEntry, as profile: Profile, from: CGRect?, loud: Bool, commit: @escaping () -> Void) {
        running?.cancel()
        clear()
        guard let layer, bounds.width > 0 else { return commit() }
        let pressed = CACurrentMediaTime(), w = bounds.width, h = bounds.height
        let face = EntryFace(profile), size = (from.map { Double($0.width) } ?? Self.loose) + Self.ring * 2, cover = hypot(w, h) * 1.14
        let x = from.map { Double($0.midX - w / 2) } ?? 0, y = from.map { Double($0.midY - h / 2) } ?? 0

        let light = CAMetalLayer()
        light.frame = bounds
        light.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        let scale = max(1, min(2, window?.backingScaleFactor ?? 2) * 0.8)
        light.drawableSize = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        let drawn = EntryLight(.init(
            entry: entry, palette: ProfileEntry.palette(profile.color, picture: face.colours), picture: face.pixels, ring: ProfileEntry.colour(profile.color),
            ringFrom: (size - Self.ring * 2) / size, size: size, cover: cover, height: h, seed: profile.syncId.unicodeScalars.reduce(0) { $0 + Int($1.value) }),
            on: light, pressed: pressed, held: HarborEnvironment.current["HARBOR_DEV_ENTRY_AT"].flatMap(Double.init))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if drawn != nil { put(light, on: layer) } else {
            // No light to be had: the dark alone, by the same clock.
            let dark = CALayer()
            dark.frame = bounds
            dark.backgroundColor = .black
            dark.opacity = 0
            put(dark, on: layer)
            let fade = CAKeyframeAnimation(keyPath: "opacity"), depth = ProfileEntry.depth(size: size, cover: cover)
            fade.values = (0...24).map { entry.light(depth, Double($0) / 24 * entry.endAt).cover }
            dark.add(Self.timed(fade, entry.endAt, from: pressed, on: dark), forKey: "cover")
        }
        let copy = disc(face.image, colour: profile.color, inset: Self.ring / size)
        copy.position = CGPoint(x: w / 2, y: h / 2)
        copy.opacity = 0
        put(copy, on: layer)
        let path = entry.disc(x: x, y: y, size: size, cover: cover, merged: drawn != nil && face.pixels != nil)
        let times = path.map { NSNumber(value: $0.offset) }
        func along(_ key: String, _ values: [Any]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: key)
            (a.values, a.keyTimes) = (values, times)
            return a
        }
        let move = CAAnimationGroup()
        // The view counts from its bottom.
        move.animations = [along("position", path.map { NSValue(point: CGPoint(x: w / 2 + $0.x, y: h / 2 - $0.y)) }),
                           along("transform.scale", path.map { $0.size / Self.disc }), along("opacity", path.map { $0.opacity })]
        copy.add(Self.timed(move, entry.discLasts, from: pressed, on: copy), forKey: "path")
        CATransaction.commit()

        covering = true
        buttons(false, over: entry.coverIn / 1000)
        if loud { EntrySound.play(entry.gather > 0 ? .launch : .change) }
        running = Task { [weak self] in
            func until(_ ms: Double) async -> Bool {
                try? await Task.sleep(for: .seconds(max(0, pressed + ms / 1000 - CACurrentMediaTime())))
                return !Task.isCancelled
            }
            // Whatever comes after, the change itself is always made.
            _ = await until(entry.commitAt)
            commit()
            guard await until(entry.uncoverAt), let self else { return }
            covering = false
            buttons(true, over: 0.4)
            guard await until(entry.endAt + 120) else { return }
            clear()
        }
    }

    private func put(_ l: CALayer, on layer: CALayer) {
        layer.addSublayer(l)
        layers.append(l)
    }

    private func clear() {
        layers.forEach { $0.removeFromSuperlayer() }
        layers = []
        if covering { covering = false; buttons(true, over: 0) }
    }

    private static func timed<A: CAAnimation>(_ a: A, _ ms: Double, from pressed: CFTimeInterval, on layer: CALayer) -> A {
        a.duration = ms / 1000
        a.beginTime = layer.convertTime(pressed, from: nil)
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        return a
    }

    private func buttons(_ on: Bool, over seconds: Double) {
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = seconds
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(kind)?.animator().alphaValue = on ? 1 : 0 }
        }
    }

    /// Drawn large and scaled down, so it is still sharp as it grows.
    private func disc(_ image: CGImage?, colour: String, inset: Double) -> CALayer {
        let side = Self.disc, ring = CALayer(), face = CALayer()
        ring.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        ring.cornerRadius = side / 2
        ring.backgroundColor = Color(css: colour).cgColor
        face.frame = ring.bounds.insetBy(dx: side * inset, dy: side * inset)
        face.cornerRadius = face.bounds.width / 2
        face.masksToBounds = true
        face.contents = image
        face.contentsGravity = .resizeAspectFill
        face.backgroundColor = Color(css: colour).cgColor
        ring.addSublayer(face)
        return ring
    }
}

/// A profile's picture as the entry needs it: whole for the copy, small for the light, and its colours.
@MainActor
struct EntryFace {
    let image: CGImage?
    /// Nil for a profile that shows its letters: there is nothing in them to turn into strands.
    let pixels: [UInt8]?
    let colours: [ProfileEntry.RGB]

    init(_ p: Profile) {
        let own = OwnPictures.shared.image(p.syncId) ?? p.avatar.flatMap(BundledAvatars.image)
        let picture = own?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            ?? p.avatar.flatMap { $0.hasPrefix("http") ? ImageCache.shared.nearest($0, pixels: ImageCache.bucket(192)) : nil }
        guard let picture else {
            image = ImageRenderer(content: Avatar(profile: p, size: 512)).cgImage
            (pixels, colours) = (nil, [])
            return
        }
        image = picture
        pixels = Self.square(picture, EntryLight.pictureSide)
        colours = Self.square(picture, 24).map(ProfileEntry.colours(in:)) ?? []
    }

    /// The middle square, RGBA, its top row first.
    private static func square(_ image: CGImage, _ side: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: side * side * 4)
        let w = Double(image.width), h = Double(image.height), k = Double(side) / min(w, h)
        let done = out.withUnsafeMutableBytes { raw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: (Double(side) - w * k) / 2, y: (Double(side) - h * k) / 2, width: w * k, height: h * k))
            return true
        }
        return done ? out : nil
    }
}

/// The sound that goes with it. The two files are what the released app's own profile-entry-sound.ts
/// renders for its two cuts: time 0 is the press, and the hit is where the light has it.
@MainActor
enum EntrySound {
    enum Cut: String { case launch = "entry-launch", change = "entry-switch" }
    private static var players: [Cut: AVAudioPlayer] = [:]

    static func prepare(_ cut: Cut) {
        guard players[cut] == nil, let file = Bundle.main.url(forResource: cut.rawValue, withExtension: "caf", subdirectory: "Sounds") else { return }
        players[cut] = try? AVAudioPlayer(contentsOf: file)
        players[cut]?.prepareToPlay()
    }

    static func play(_ cut: Cut) {
        prepare(cut)
        players[cut]?.currentTime = 0
        players[cut]?.play()
    }
}
