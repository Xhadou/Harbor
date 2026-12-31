import AppKit
import HarborKit
import SwiftUI

// What Settings shows of the picture itself: what a choice looks like and what it comes to.

/// The released app's own comparison pictures (public/shader-demos, settings-preview), bundled by build-app.sh.
enum DemoPictures {
    static func url(_ pack: String, _ side: String) -> URL? { Bundle.main.url(forResource: side, withExtension: "webp", subdirectory: "shader-demos/\(pack)") }
    static func has(_ pack: String) -> Bool { url(pack, "before") != nil && url(pack, "after") != nil }
    static var coast: URL? { Bundle.main.url(forResource: "harbor-coast-anime", withExtension: "jpg", subdirectory: "shader-demos") }
}

/// "See the difference": a frame with the shader and without, a line between them that can be moved
/// (shaders-panel/before-after.tsx).
struct BeforeAfter: View {
    let pack: String
    @State private var open = false
    @State private var at = 50.0
    @State private var pictures: (before: NSImage, after: NSImage)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 12, weight: .medium))
                    Text(open ? tr("Hide preview") : tr("See the difference")).font(.system(size: 13, weight: .semibold)).contentTransition(.opacity)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                }
                .foregroundStyle(open ? Theme.ink : Theme.inkMuted)
                .frame(height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(open ? .isSelected : [])
            if open {
                Group {
                    if let pictures { shown(pictures) } else { Text(tr("Preview unavailable")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
                }
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: open, initial: true) {
            guard open, pictures == nil, let b = DemoPictures.url(pack, "before").flatMap(NSImage.init(contentsOf:)), let a = DemoPictures.url(pack, "after").flatMap(NSImage.init(contentsOf:)) else { return }
            pictures = (b, a)
        }
    }

    private func shown(_ p: (before: NSImage, after: NSImage)) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // The left is the left in every language: the slider under it runs the same way.
            Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    GeometryReader { g in
                        let x = g.size.width * at / 100
                        ZStack(alignment: .topLeading) {
                            frame(p.before, g.size)
                            frame(p.after, g.size).mask(alignment: .leading) { Rectangle().frame(width: x) }
                            Rectangle().fill(.white).frame(width: 2).shadow(color: .black.opacity(0.6), radius: 3).offset(x: x - 1)
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { at = min(max($0.location.x / g.size.width * 100, 0), 100) })
                    }
                }
                .overlay(alignment: .topLeading) { chip(tr("After")) }
                .overlay(alignment: .topTrailing) { chip(tr("Before")) }
                .clipShape(.rect(cornerRadius: 10))
            Slider(value: $at, in: 0...100, step: 5).labelsHidden().tint(Theme.ink).controlSize(.small).accessibilityLabel(tr("Compare before and after"))
            Text(tr("Comparison by {credit}", ["credit": tr("Harbor, from a public domain frame")])).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(12)
        .background(Theme.elevated, in: .rect(cornerRadius: 12))
        .frame(maxWidth: 640, alignment: .leading)
    }

    private func frame(_ i: NSImage, _ size: CGSize) -> some View {
        Image(nsImage: i).resizable().interpolation(.high).scaledToFill().frame(width: size.width, height: size.height).clipped()
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .bold)).textCase(.uppercase).kerning(0.6).foregroundStyle(Theme.ink)
            .padding(.horizontal, 8).frame(height: 22).background(Theme.canvas.opacity(0.85), in: .rect(cornerRadius: 6)).padding(8).allowsHitTesting(false)
    }
}

// MARK: Motion smoothing

/// The same pan twice, once in a film's 24 steps a second and once as smooth as the display
/// (anime-panel/motion-compare.tsx). Core Animation moves it; the app does nothing while it runs.
struct MotionCompare: View {
    @State private var paused = false
    @State private var inView = false
    @State private var picture: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Before and after")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(tr("The same slow camera pan, with motion smoothing off and on.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 16)
                if !reduceMotion { Button(paused ? tr("Play preview") : tr("Pause preview")) { paused.toggle() }.buttonStyle(.setting) }
            }
            HStack(spacing: 14) {
                side(tr("Smoothing off"), smooth: false)
                side(tr("Smoothing on"), smooth: true)
            }
        }
        .onScrollVisibilityChange(threshold: 0.1) { inView = $0 }
        .task { if picture == nil { picture = DemoPictures.coast.flatMap(NSImage.init(contentsOf:)) } }
    }

    private func side(_ words: String, smooth: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { Pan(picture: picture, smooth: smooth, still: reduceMotion, runs: inView && !paused) }
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: 12))
            Text(words).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private struct Pan: NSViewRepresentable {
        let picture: NSImage?
        let smooth: Bool, still: Bool, runs: Bool

        func makeNSView(context: Context) -> PanView { PanView(smooth: smooth) }
        func updateNSView(_ v: PanView, context: Context) { v.show(picture, still: still, runs: runs) }
    }

    /// 1.2 seconds of rest, 8 of movement, and a fade before it starts over.
    private final class PanView: NSView {
        private let art = CALayer()
        private let smooth: Bool
        private var still = false, runs = true
        private var laid = CGSize.zero
        private var watch: NSObjectProtocol?

        init(smooth: Bool) {
            self.smooth = smooth
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            art.contentsGravity = .resizeAspectFill
            art.masksToBounds = true
            layer?.addSublayer(art)
        }

        required init?(coder: NSCoder) { fatalError() }
        isolated deinit { watch.map(NotificationCenter.default.removeObserver) }

        func show(_ picture: NSImage?, still: Bool, runs: Bool) {
            if art.contents == nil, let picture { art.contents = picture; restart() }
            if still != self.still { self.still = still; restart() }
            if runs != self.runs { self.runs = runs; hold() }
        }

        override func layout() {
            super.layout()
            if bounds.size != laid { laid = bounds.size; restart() }
        }

        /// A covered window has nobody to show it to.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch.map(NotificationCenter.default.removeObserver)
            watch = window.map { w in
                NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.hold() } }
            }
            restart()
        }

        private func restart() {
            guard let layer, laid.width > 0 else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            art.removeAllAnimations()
            layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
            let wide = laid.width * 1.45, far = wide - laid.width
            art.frame = CGRect(x: still ? -far / 2 : 0, y: 0, width: wide, height: laid.height)
            if !still, window != nil {
                let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
                if smooth {
                    move.values = [0, 0, -far, -far]
                    move.keyTimes = [0, 1.2, 9.2, 11].map { NSNumber(value: $0 / 11) }
                } else {
                    move.calculationMode = .discrete
                    move.values = (0...192).map { (i: Int) -> CGFloat in -far * CGFloat(i) / 192 }
                    let steps: [Double] = (1...192).map { (i: Int) -> Double in 1.2 + Double(i) / 24 }
                    let times: [Double] = [0] + steps + [11]
                    move.keyTimes = times.map { NSNumber(value: $0 / 11) }
                }
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 1, 1, 0, 0]
                fade.keyTimes = [0, 0.4, 10, 10.4, 11].map { NSNumber(value: $0 / 11) }
                for (name, a) in [("move", move), ("fade", fade)] {
                    a.duration = 11
                    a.repeatCount = .infinity
                    a.isRemovedOnCompletion = false
                    art.add(a, forKey: name)
                }
            }
            CATransaction.commit()
            hold()
        }

        /// Stops where it is, and goes on from there.
        private func hold() {
            guard let layer else { return }
            let go = runs && window?.occlusionState.contains(.visible) == true
            if go, layer.speed == 0 {
                let at = layer.timeOffset
                layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
                layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - at
            } else if !go, layer.speed != 0 {
                layer.timeOffset = layer.convertTime(CACurrentMediaTime(), from: nil)
                layer.speed = 0
            }
        }
    }
}

// MARK: Video tuning

/// The tone-mapping curves, each drawn (mpv-panel/dials.tsx).
struct ToneCurvePart: View {
    let model: AppModel

    static let kinds: [(value: String, label: String)] = [
        ("", trKey("Auto (recommended)")), ("bt.2390", trKey("Reference (bt.2390)")), ("hable", trKey("Filmic (Hable)")), ("mobius", trKey("Balanced (Mobius)")),
        ("reinhard", trKey("Soft (Reinhard)")), ("spline", trKey("Modern (Spline)")),
    ]

    var body: some View {
        let now = model.tweak("tone-mapping") ?? ""
        VStack(alignment: .leading, spacing: 14) {
            SettingLine(id: "mpvTweaks.tone-mapping", title: tr("Tone-mapping curve"),
                        desc: tr("Controls how bright highlights are reduced to fit your display. The diagrams illustrate each curve."), step: { step(now, $0) }) {}
                .padding(.horizontal, -14)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 10)], spacing: 10) {
                ForEach(Self.kinds, id: \.value) { k in Card(label: tr(k.label), kind: k.value, on: k.value == now) { put(k.value) } }
            }
            .animation(Motion.quick, value: now)
        }
    }

    private func put(_ v: String) { model.setTweaks(["tone-mapping": v.isEmpty ? nil : v]) }

    private func step(_ now: String, _ by: Int) {
        let i = (Self.kinds.firstIndex { $0.value == now } ?? 0) + by
        if Self.kinds.indices.contains(i) { put(Self.kinds[i].value) }
    }

    private struct Card: View {
        let label: String
        let kind: String
        let on: Bool
        let pick: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 9) {
                    ZStack {
                        Line(points: [0, 1]).stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 4])).opacity(0.35)
                        Line(points: ToneCurve.points(kind)).stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    .padding(3).frame(height: 40)
                    Text(label).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                }
                .environment(\.layoutDirection, .leftToRight)
                .foregroundStyle(on ? Theme.canvas : over ? Theme.ink : Theme.inkMuted)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(on ? Theme.ink : over ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { over = $0 }
            .animation(.easeOut(duration: 0.15), value: over)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private struct Line: Shape {
        let points: [Double]
        func path(in r: CGRect) -> Path {
            Path { p in
                p.addLines(points.enumerated().map { CGPoint(x: r.minX + r.width * Double($0.offset) / Double(points.count - 1), y: r.maxY - r.height * $0.element) })
            }
        }
    }
}

/// How much is read ahead, and what that takes (mpv-panel/buffer.tsx).
struct BufferPart: View {
    let model: AppModel

    private static let sizes: [(String, String, String)] = [
        ("auto", trKey("Auto"), trKey("Sizes the cache from this computer's memory: about 1/16 of RAM, between 256 MB and 1 GB, split 75% ahead and 25% behind. Recommended for most connections.")),
        ("small", trKey("Small"), trKey("Uses less memory and starts quickly. Best for a stable connection.")),
        ("medium", trKey("Medium"), trKey("Reads up to two minutes ahead to cover brief connection drops.")),
        ("large", trKey("Large"), trKey("Reads up to ten minutes ahead. Uses more memory to help with an unstable connection.")),
        ("max", trKey("Maximum"), trKey("Reads up to thirty minutes ahead. Uses the most memory and may take longer to start.")),
    ]

    var body: some View {
        let p = BufferProfile(settings: model.settings)
        let now = model.setting("mpvBufferSize")?.string ?? "auto", i = Self.sizes.firstIndex { $0.0 == now } ?? 0
        let warn = p.capped ? tr("Capped to {size} to protect memory.", ["size": p.size]) : now == "max" ? tr("Holds up to {size} in memory while a video plays.", ["size": p.size]) : nil
        SettingLines {
            SettingLine(id: "mpvBufferSize", title: tr("Buffer size"), desc: [tr(Self.sizes[i].2), warn].compactMap { $0 }.joined(separator: "\n"), step: { by in
                if Self.sizes.indices.contains(i + by) { put(Self.sizes[i + by].0) }
            }) {
                Segments(options: Self.sizes.map { ($0.0, tr($0.1)) }, picked: Self.sizes[i].0, pick: put)
            }
            fact(tr("Reads ahead"), tr("Target amount downloaded ahead, within the memory limit."), time(p.ahead))
            fact(tr("Memory cap"), tr("Maximum memory used for buffered video, ahead and behind."), p.size)
            fact(tr("Wait before playing"), tr("Amount of video buffered before playback starts. This is not a fixed loading delay."), p.wait > 0 ? time(p.wait) : tr("None"))
        }
        .animation(Motion.quick, value: now)
    }

    private func put(_ v: String) { model.change("mpvBufferSize", .string(v)) }

    private func time(_ s: Int) -> String { s >= 60 ? tr("{n} min", ["n": Int((Double(s) / 60).rounded())]) : tr("{n} sec", ["n": s]) }

    private func fact(_ title: String, _ desc: String, _ value: String) -> some View {
        SettingLine(id: "buffer.\(title)", title: title, desc: desc) {
            Text(value).font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
        }
    }
}

/// What the choices of the other tabs come to, unfolded under the viewer's own lines.
struct GeneratedOptions: View {
    let model: AppModel
    @State private var open = false

    var body: some View {
        let text = MpvTuning.generated(model.settings)
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                        Text(tr("View generated mpv options")).font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(open ? Theme.ink : Theme.inkMuted).frame(height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(open ? .isSelected : [])
                if open {
                    Text(verbatim: text).font(.system(size: 13, design: .monospaced)).foregroundStyle(Theme.inkMuted).lineSpacing(3).textSelection(.enabled)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
                        .environment(\.layoutDirection, .leftToRight)
                        .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
        }
    }
}

/// Whose choices Smart picture's are.
struct SmartCreditPart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("The choices follow mpv-anime-build by Chinna95P, and its tuned shader files are used."))
                .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "https://github.com/Chinna95P/mpv-anime-build")!) {
                HStack(spacing: 5) {
                    Text(verbatim: "Chinna95P/mpv-anime-build").underline()
                    Image(systemName: "arrow.up.forward").font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: The pages

extension SettingsCatalog {
    static let motion = SettingsPage(id: "anime", label: trKey("Smooth motion"), symbol: "film.stack", under: .playback,
                                                    about: trKey("Make camera movement look smoother."), tabs: [
        SettingsTab(id: "smooth", label: trKey("Motion"), sections: [
            SettingsSection(title: trKey("Smooth motion"), rows: [
                toggle("playerMotionInterp", trKey("Motion smoothing"),
                       trKey("Smooths camera movement using Harbor's player. Works best when your screen refreshes faster than the video's frame rate.")),
            ]),
            SettingsSection(rows: [toggle("motionCompare", trKey("Before and after"))], view: .made { _ in AnyView(MotionCompare()) }),
        ]),
    ])

    static let quality = SettingsTab(id: "quality", label: trKey("Quality"), sections: [
        SettingsSection(rows: [
            SettingsRow(id: "mpvQuality", label: trKey("Picture quality"), control: .menu { _ in
                [("performance", trKey("Smooth on weak PCs")), ("balanced", trKey("Balanced")), ("quality", trKey("Maximum quality"))].map { SettingsOption(value: $0.0, label: $0.1) }
            }, says: { model in
                let what = switch model.setting("mpvQuality")?.string {
                case "performance": tr("Reduces video processing to help older computers play smoothly and use less power.")
                case "quality": tr("Sharper upscaling and smoother color gradients. Best with a powerful graphics card.")
                default: tr("Good picture quality with moderate graphics use. Recommended for most computers.")
                }
                return what + "\n" + tr("Balance picture quality and performance. Changes apply to the next video you play.")
            }),
        ]),
        SettingsSection(title: trKey("Compatibility"), subtitle: trKey("Try these if video shows a black screen, incorrect colors, or other picture problems."), rows: [
            SettingsRow(id: "mpvHwdec", label: trKey("Hardware acceleration"), control: .menu { _ in
                [("auto", trKey("Auto")), ("on", trKey("Force on")), ("off", trKey("Off (use CPU)"))].map { SettingsOption(value: $0.0, label: $0.1) }
            }, says: { model in
                switch model.setting("mpvHwdec")?.string {
                case "on": tr("Always requests hardware decoding. Switch back to Auto if a video will not play.")
                case "off": tr("Uses the processor to decode video. Try this if hardware decoding causes picture problems.")
                default: tr("Uses the graphics card when supported, with a processor fallback. Recommended for most computers.")
                }
            }),
            toggle("mpvForceYuv420p", trKey("Simple color mode"), trKey("Converts video to 8-bit color for compatibility with older graphics cards. This disables HDR.")),
        ]),
    ])

    static let soundEffects = SettingsSection(
        title: trKey("Sound effects"), subtitle: trKey("Subtle audio feedback as you navigate and click. Off by default; pick a style to turn it on."), rows: [
            menu("soundTheme", trKey("Sound style"), trKey("Pick a style to turn interface sounds on."),
                 [("none", trKey("Off")), ("glass", trKey("Glass")), ("modern", trKey("Modern")), ("retro", trKey("Retro")), ("cinematic", trKey("Cinematic"))]),
            SettingsRow(id: "sfxVolume", label: trKey("Sound effects volume"), desc: trKey("How loud the interface sounds are."),
                        control: .slider(0...100, step: 5, unit: .wholePercent), shown: hears, set: { model, v in
                            guard model.setting("sfxVolume")?.looseDouble != v.looseDouble else { return }
                            model.change("sfxVolume", v)
                            SoundDesk.shared.play(.click)
                        }),
            toggle("playerVolumeSfx", trKey("Player volume sounds"), trKey("Play a short sound when changing the player volume. Off by default."), shown: hears),
        ])

    private static let hears: @MainActor (AppModel) -> Bool = { SoundStyle(rawValue: $0.setting("soundTheme")?.string ?? "") != nil }
}
