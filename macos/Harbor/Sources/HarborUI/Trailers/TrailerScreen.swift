import AppKit
import HarborEngine
import HarborKit
import HarborPlayer
import SwiftUI

/// The trailer asked for with its button, over the whole window.
struct TrailerRequest: Equatable {
    var title: TitleRef
    var ids: [String]
    /// The button it grows out of, in the window.
    var origin: CGRect?
    /// A clip that isn't a trailer: where it is published, and the page of its publisher's own player.
    var address: String?
    var page: String?
}

/// The trailer with its own few controls (trailer-overlay.tsx, native-trailer-player.tsx).
struct TrailerScreen: View {
    let model: AppModel
    let request: TrailerRequest

    @State private var reel = TrailerReel(goesOn: true)
    @State private var failed = false
    /// The publisher's player stands in the frame.
    @State private var chosen = false
    @State private var chrome = true
    @State private var quiet: Task<Void, Never>?
    @State private var remaining = false
    @State private var overBars = false
    @State private var pip = TrailerPip()
    @State private var cast: TrailerCast?
    @State private var file: String?
    @FocusState private var focused: Bool
    private static let speeds = [1, 1.25, 1.5, 2.0]

    var body: some View {
        GeometryReader { g in
            let w = min(1280, g.size.width * 0.86, (g.size.height - 150) * 16 / 9)
            ZStack {
                Color.black.contentShape(Rectangle()).onTapGesture(perform: close)
                ZStack {
                    Color.black
                    if let page = request.page { if chosen { ClipPage(address: page).transition(.opacity) } } else if let player = reel.player {
                        PlayerVideoView(player: player).opacity(reel.ready ? 1 : 0)
                            .contentShape(Rectangle())
                            .onTapGesture(perform: toggle)
                    }
                    if pip.on || cast?.device != nil { elsewhere.transition(.opacity) }
                    if failed { fallback.transition(.opacity) } else if request.page != nil ? !chosen : !reel.ready { loader.transition(.opacity) }
                    if reel.ready, let state = reel.state {
                        if state.waiting && !reel.ended { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                        if cast?.device == nil { bars(state).opacity(chrome || state.paused || reel.ended || pip.on ? 1 : 0) }
                    }
                }
                .frame(width: w, height: w * 9 / 16)
                .clipShape(.rect(cornerRadius: TrailerPip.corner, style: .continuous))
                .onContinuousHover { if case .active = $0 { wake() } }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .pages) } action: { [pip] in pip.place = $0 }
                .animation(.easeInOut(duration: 0.35), value: reel.ready)
                .animation(Motion.quick, value: failed)
                .animation(Motion.quick, value: chrome)
                .animation(Motion.quick, value: reel.state?.waiting)
                HStack(spacing: 14) {
                    if let a = request.address, let u = URL(string: a) { QuietButton(title: request.page == nil ? tr("Open on YouTube") : tr("Watch on ESPN"), symbol: "arrow.up.forward") { NSWorkspace.shared.open(u) } }
                    Text(tr("Esc or click outside to close")).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).allowsHitTesting(false)
                }
                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 26)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 12) {
                    if let cast, !cast.devices.isEmpty, !failed, file != nil { TrailerCastButton(cast: cast, pick: send, stop: comeBack).transition(.opacity) }
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).contentShape(Circle()) }
                        .buttonStyle(.plain).foregroundStyle(Theme.ink).glassEffect(.regular.interactive(), in: .circle)
                        .help(closes).accessibilityLabel(closes)
                }
                .padding(.trailing, 28).padding(.top, 52)
            }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .holdsKeys($focused, when: true, model: model)
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(phases: [.down, .repeat], action: key)
        .task { await start() }
        .task { let c = TrailerCast(app: model); cast = c; await c.look() }
        .onDisappear {
            quiet?.cancel(); pip.end(); reel.close()
            if let cast, cast.device != nil { Task { _ = await cast.stop() } }
        }
    }

    private func start() async {
        // The movement in first; making a player takes longer than a frame.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        if request.page != nil { withAnimation(.easeInOut(duration: 0.35)) { chosen = true }; return }
        guard let feed = await model.extras.trailers.film(request.ids) else {
            if !Task.isCancelled { failed = true }
            return
        }
        guard !Task.isCancelled else { return }
        file = feed.url
        reel.play(feed, start: 0, loop: false, muted: false, fill: false)
        wake()
        // A file that can't be played says so rather than loading for ever.
        while !Task.isCancelled, !reel.ready {
            if reel.state?.error != nil { failed = true; return }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    private func close() { model.closeTrailer() }
    private var closes: String { request.address == nil ? tr("Close trailer") : tr("Close video") }

    private func wake() {
        chrome = true
        quiet?.cancel()
        quiet = Task {
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled, !overBars { chrome = false }
        }
    }

    private func toggle() {
        guard reel.ready else { return }
        if let cast, cast.device != nil { return cast.toggle() }
        if reel.ended { reel.again() } else { reel.player?.togglePause() }
        wake()
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        guard let player = reel.player, let state = reel.state else { return .ignored }
        switch press.key {
        case .space: toggle()
        case .leftArrow: move(by: -10)
        case .rightArrow: move(by: 10)
        case .upArrow: volume(state.volume + 5)
        case .downArrow: volume(state.volume - 5)
        default:
            switch press.characters.lowercased() {
            case "m": player.setMuted(!state.muted)
            case "p": if press.phase == .down { float() }
            default: return .ignored
            }
        }
        wake()
        return .handled
    }

    private func move(by s: Double) {
        guard let state = reel.state, let d = state.duration else { return }
        go(min(max(state.position + s, 0), d - 0.5))
    }

    private func go(_ s: Double) {
        if reel.ended { reel.again() }
        reel.player?.seek(to: s)
    }

    private func volume(_ v: Double) {
        reel.player?.setVolume(min(max(v, 0), 100))
        if v > 0 { reel.player?.setMuted(false) }
    }

    private func float() {
        guard reel.ready, cast?.device == nil, let player = reel.player else { return }
        if pip.on { pip.leave() } else { pip.enter(player, name: request.title.name, press: toggle) }
    }

    private func send(_ d: Casting.Device) {
        guard let cast, let file, let state = reel.state else { return }
        if pip.on { pip.leave() }
        let ran = !state.paused
        reel.player?.pause()
        Task { if await !cast.start(file, title: request.title.name, poster: request.title.poster, at: reel.ended ? 0 : state.position, on: d), ran { reel.player?.play() } }
    }

    private func comeBack() {
        Task {
            if let at = await cast?.stop(), at > 1 { go(at) }
            reel.player?.play()
        }
    }

    // MARK: Parts

    /// What stands where the picture was while it is in the small window or on a television.
    private var elsewhere: some View {
        VStack(spacing: 18) {
            if let cast, let d = cast.device {
                Image(systemName: "tv").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkMuted)
                Text(cast.joining ? tr("Connecting to {name}…", ["name": d.name]) : tr("Playing on {name}", ["name": d.name])).font(Typeface.lead).foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    Button(cast.playing ? tr("Pause") : tr("Play"), systemImage: cast.playing ? "pause.fill" : "play.fill") { cast.toggle() }.buttonStyle(OnArtButton(primary: true)).disabled(cast.joining)
                    Button(tr("Stop casting"), systemImage: "xmark") { comeBack() }.buttonStyle(OnArtButton())
                }
            } else {
                Image(systemName: "pip").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkMuted)
                Text(tr("Picture in Picture")).font(Typeface.lead).foregroundStyle(Theme.ink)
                Button(tr("Exit Picture in Picture"), systemImage: "pip.exit") { pip.leave() }.buttonStyle(OnArtButton())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
    }

    private var loader: some View {
        VStack(spacing: 26) {
            TitlePlate(title: request.title, logoHeight: 120, logoWidth: 420, fontSize: 48)
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(request.address == nil ? tr("Loading trailer") : tr("Loading videos…")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
        }
        .allowsHitTesting(false)
    }

    private var fallback: some View {
        VStack(spacing: 22) {
            TitlePlate(title: request.title, logoHeight: 96, logoWidth: 420, fontSize: 40)
            Text(request.address == nil ? tr("This trailer plays on YouTube.") : tr("Videos are unavailable right now.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            if let id = request.ids.first, let url = model.extras.trailers.watchOnline(id) {
                Button(tr("Watch on YouTube")) { NSWorkspace.shared.open(url) }.buttonStyle(OnArtButton(primary: true))
            }
        }
    }

    private func bars(_ state: PlayerState) -> some View {
        VStack(spacing: 10) {
            Spacer()
            VStack(spacing: 6) {
                TrailerLine(state: state, go: go)
                HStack(spacing: 6) {
                    Button(action: toggle) {
                        Image(systemName: reel.ended ? "arrow.counterclockwise" : state.paused ? "play.fill" : "pause.fill")
                            .font(.system(size: 21, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(BarButton()).help(reel.ended ? tr("Replay") : state.paused ? tr("Play · Space") : tr("Pause · Space"))
                    Button { remaining.toggle() } label: {
                        let d = state.duration ?? 0
                        Text("\(remaining ? "−" + clock(max(d - state.position, 0)) : clock(state.position)) / \(clock(d))")
                            .font(.system(size: 13, weight: .medium).monospacedDigit()).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(remaining ? tr("Show elapsed time") : tr("Show remaining time"))
                    Spacer()
                    Button {
                        let i = Self.speeds.firstIndex(of: state.speed) ?? 0
                        reel.player?.setSpeed(Self.speeds[(i + 1) % Self.speeds.count])
                    } label: {
                        Text("\(state.speed.formatted(.number.precision(.fractionLength(0...2))))×").font(.system(size: 14, weight: .semibold).monospacedDigit())
                    }
                    .buttonStyle(BarButton()).help(tr("Playback speed"))
                    Button(action: float) { Image(systemName: pip.on ? "pip.exit" : "pip.enter").font(.system(size: 17, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
                        .buttonStyle(BarButton()).help(tr("PiP")).accessibilityLabel(pip.on ? tr("Exit Picture in Picture") : tr("Picture in Picture"))
                    Button { reel.player?.setMuted(!state.muted) } label: {
                        Image(systemName: VolumeControl.icon(state)).font(.system(size: 17, weight: .medium)).contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(BarButton()).help(state.muted ? tr("Unmute") : tr("Mute"))
                    Slider(value: Binding(get: { state.muted ? 0 : min(state.volume, 100) }, set: { volume($0) }), in: 0...100)
                        .controlSize(.mini).tint(.white).frame(width: 96)
                        .accessibilityLabel(tr("Volume"))
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 16).padding(.top, 60)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            .onHover { overBars = $0; if !$0 { wake() } }
        }
        .foregroundStyle(.white)
    }

    private func clock(_ s: Double) -> String {
        let n = Int(s.rounded(.down))
        return "\(n / 60):\(String(format: "%02d", n % 60))"
    }
}

struct TrailerLine: View {
    let state: PlayerState
    let go: (Double) -> Void
    @State private var over = false
    @State private var held: Double?
    /// Where along it the pointer is.
    @State private var at: CGFloat?
    @State private var asked = Date.distantPast
    /// Where the pointer came to rest.
    @State private var last: Task<Void, Never>?

    var body: some View {
        GeometryReader { g in
            let d = max(state.duration ?? 0, 0.1), w = g.size.width
            let share = min(max((held ?? state.position) / d, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white).frame(width: w * share)
            }
            .frame(height: over || held != nil ? 7 : 4)
            .overlay(alignment: .leading) {
                Circle().fill(.white).frame(width: 14, height: 14).offset(x: w * share - 7).opacity(over || held != nil ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if let x = held.map({ w * $0 / d }) ?? at, state.duration != nil {
                    Text(verbatim: clockText(min(max(x / w, 0), 1) * d)).font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 9).frame(height: 26).background(.black.opacity(0.88), in: .rect(cornerRadius: 7)).fixedSize()
                        .frame(width: 0).offset(x: min(max(x, 26), w - 26), y: -26)
                        .transition(.opacity).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { p in
                if case .active(let to) = p { if at == nil { withAnimation(Motion.quick) { at = to.x } } else { at = to.x }; over = true } else { withAnimation(Motion.quick) { at = nil }; over = false }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged {
                    let to = min(max($0.location.x / w, 0), 1) * d
                    guard to != held else { return }
                    held = to
                    // The picture goes along, a step at a time.
                    last?.cancel()
                    if Date().timeIntervalSince(asked) > 0.08 { asked = Date(); go(to) } else {
                        last = Task { if (try? await Task.sleep(for: .milliseconds(80))) != nil { asked = Date(); go(to) } }
                    }
                }
                .onEnded { _ in
                    last?.cancel()
                    if let held { go(held) }
                    Task { try? await Task.sleep(for: .milliseconds(250)); held = nil }
                })
            .animation(Motion.quick, value: over)
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}

extension AppModel {
    func showTrailer(_ request: TrailerRequest) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { trailer = request }
    }

    func closeTrailer() {
        withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { trailer = nil }
    }
}

/// Grows out of the button that asked for it and goes back into it.
struct GrowsFrom: ViewModifier, Animatable {
    var progress: Double
    let origin: CGRect?

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.visualEffect { [progress, origin] c, g in
            let size = g.size, o = origin ?? CGRect(x: size.width * 0.05, y: size.height * 0.05, width: size.width * 0.9, height: size.height * 0.9)
            let from = max(o.width / max(size.width, 1), 0.02)
            let scale = from + (1 - from) * progress
            return c.scaleEffect(scale)
                .offset(x: (o.midX - size.width / 2) * (1 - progress), y: (o.midY - size.height / 2) * (1 - progress))
                .opacity(min(1, progress * 2.2))
        }
    }
}

extension AnyTransition {
    static func grows(from origin: CGRect?) -> AnyTransition {
        .modifier(active: GrowsFrom(progress: 0, origin: origin), identity: GrowsFrom(progress: 1, origin: origin))
    }
}

/// From the very top of a title's page, scrolling on upwards opens its trailer (use-scroll-up-trailer.ts).
struct ScrollUpTrailer: ViewModifier {
    let on: Bool
    let open: () -> Void
    @State private var pull = Pull()

    @MainActor private final class Pull {
        var monitor: Any?
        var sum = 0.0, last = 0.0, fired = false, atTop = true, open: () -> Void = {}

        func take(_ e: NSEvent) {
            guard atTop, e.scrollingDeltaY > 0 else { sum = 0; if !atTop { fired = false }; return }
            guard !fired else { return }
            if e.timestamp - last > 0.7 { sum = 0 }
            last = e.timestamp
            sum += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 10
            if sum >= 160 { fired = true; sum = 0; open() }
        }

        func watch(_ on: Bool) {
            if on, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                    MainActor.assumeIsolated { self?.take(e) }
                    return e
                }
            } else if !on, let m = monitor {
                NSEvent.removeMonitor(m)
                monitor = nil
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: on, initial: true) { _, on in pull.open = open; pull.watch(on) }
            .onGeometryChange(for: Bool.self) { heroShare($0) >= 1 } action: { [pull] top in pull.atTop = top }
            .onDisappear { pull.watch(false) }
    }
}
