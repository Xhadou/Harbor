import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// The player over the whole window: the picture, and the controls over it (transport.tsx).
struct PlayerScreen: View {
    let app: AppModel
    @State private var model: PlayerModel
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(app: AppModel, request: PlaybackRequest) {
        self.app = app
        _model = State(initialValue: PlayerModel(request: request, app: app))
    }

    private var state: PlayerState { model.state }

    var body: some View {
        ZStack {
            Color.black
            PlayerVideoView(player: model.player)
            if !model.awaitingFrame, state.buffering || state.seeking {
                ProgressView().controlSize(.large).tint(.white)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            ControlsOverlay(model: model)
                .opacity(model.controlsShown ? 1 : 0)
                .allowsHitTesting(model.controlsShown)
                .animation(model.controlsShown ? Motion.quick : .easeOut(duration: 0.4), value: model.controlsShown)
            pills
            cover
        }
        .animation(Motion.pick(.easeOut(duration: 0.32), reduce: reduceMotion), value: model.awaitingFrame)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.failure)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: state.buffering || state.seeking)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onContinuousHover { phase in if case .active = phase { model.activity() } }
        .onTapGesture(count: 2) { NSApp.keyWindow?.toggleFullScreen(nil) }
        .onTapGesture { model.activity(); model.player.togglePause() }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            model.start()
        }
        .onChange(of: model.controlsShown) { _, on in WindowButtons.show(on) }
        .onDisappear { WindowButtons.show(true) }
        .onKeyPress(phases: [.down, .repeat, .up]) { press in key(press) }
    }

    // MARK: What stands before the film or in its place

    @ViewBuilder private var cover: some View {
        if let swarm = model.swarm, !model.awaitingFrame, model.controlsShown, app.playerExtras.peerChip {
            SwarmChip(swarm: swarm)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 78).padding(.top, 104)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
        if model.awaitingFrame, model.failure == nil {
            LoaderView(request: model.request, swarm: model.swarm, buffering: state.buffering, cancel: { model.close() }, retry: { model.retry() })
                .transition(.opacity)
        }
        if let failure = model.failure {
            ZStack {
                FilmBackdrop(request: model.request).contentShape(Rectangle()).onTapGesture {}
                SourceErrorCard(error: failure, retry: { model.retry() }, choose: model.request.source == nil ? nil : { model.chooseSource() })
            }
            .overlay(alignment: .topLeading) { BackButton(action: { model.close() }) }
            .transition(.opacity)
        }
    }

    // MARK: Skip pill and Up Next

    private var pills: some View {
        VStack(alignment: .trailing, spacing: 12) {
            Spacer()
            if let s = model.activeSkip {
                Button { model.skipNow() } label: {
                    Label(skipLabel(s.kind), systemImage: "forward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 20).frame(height: 42)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.opacity.combined(with: .offset(x: 16)))
            }
            if model.undo != nil {
                Button { model.undoSkip() } label: {
                    Label(tr("Undo skip"), systemImage: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16).frame(height: 36)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.opacity.combined(with: .offset(x: 16)))
            }
            if let left = model.upNextLeftMs, let next = model.nextVideo {
                UpNextCard(title: model.request.title, video: next, leftMs: left, countdownMs: model.plan?.countdownMs,
                           play: model.playNext, cancel: model.dismissUpNext)
                    .transition(.opacity.combined(with: .offset(x: 24)))
            }
        }
        .padding(.trailing, 28)
        .padding(.bottom, model.controlsShown ? 150 : 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.activeSkip)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.undo)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.upNextLeftMs == nil)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.controlsShown)
    }

    private func skipLabel(_ kind: SkipKind) -> String {
        switch kind {
        case .intro: tr("Skip Intro")
        case .recap: tr("Skip Recap")
        case .outro: tr("Skip Credits")
        }
    }

    // MARK: Keys (use-keyboard-shortcuts.ts, hotkeys.ts)

    private func key(_ press: KeyPress) -> KeyPress.Result {
        let shift = press.modifiers.contains(.shift)
        if press.modifiers.contains(.command) { return .ignored }
        if press.key == .space {
            switch press.phase {
            case .down: model.spaceDown()
            case .up: model.spaceUp()
            default: break
            }
            model.activity()
            return .handled
        }
        guard press.phase != .up else { return .ignored }
        let back = app.seekBackSec, forward = app.seekForwardSec
        switch press.key {
        case .leftArrow: model.seek(by: shift ? -app.seekShortSec : -back)
        case .rightArrow: model.seek(by: shift ? app.seekShortSec : forward)
        case .upArrow: model.volume(by: shift ? 50 : 5)
        case .downArrow: model.volume(by: shift ? -50 : -5)
        case .home: model.player.seek(to: 0)
        case .end: if let d = state.duration { model.player.seek(to: max(d - 1, 0)) }
        case .escape:
            if NSApp.keyWindow?.styleMask.contains(.fullScreen) == true { NSApp.keyWindow?.toggleFullScreen(nil) } else { model.close() }
        default:
            guard press.phase == .down || press.key == .leftArrow else { return .ignored }
            switch press.characters {
            case "f", "F": NSApp.keyWindow?.toggleFullScreen(nil)
            case "k": model.skipNow()
            case "K": model.undoSkip()
            case "m", "M": model.player.setMuted(!state.muted)
            case "]", "}": model.setSpeed(state.speed + 0.25)
            case "[", "{": model.setSpeed(state.speed - 0.25)
            case ",", "<": model.seek(by: -30)
            case ".", ">": model.seek(by: 30)
            case "s": model.cycle(.sub)
            case "S": model.cycle(.sub, back: true)
            case "d", "D": model.cycle(.audio)
            case "n", "N": if model.nextVideo != nil { model.playNext() }
            case "z": nudgeSubs(-0.1)
            case "x": nudgeSubs(0.1)
            case "Z": nudgeSubs(-0.05)
            case "X": nudgeSubs(0.05)
            case let c where c.count == 1 && c.first!.isNumber:
                if let d = state.duration, let n = Int(c) { model.player.seek(to: d * Double(n) / 10) }
            default: return .ignored
            }
        }
        model.activity()
        return .handled
    }

    private func nudgeSubs(_ by: Double) {
        Task {
            let now = Double(await model.player.property("sub-delay") ?? "0") ?? 0
            model.player.set("sub-delay", String(format: "%.3f", now + by))
        }
    }
}

/// The close, minimise and zoom buttons, which fade with the player's controls.
@MainActor
enum WindowButtons {
    static func show(_ on: Bool) {
        guard let window = NSApp.windows.first(where: { $0.title == "Harbor" }) else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = on ? 0.2 : 0.4
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(kind)?.animator().alphaValue = on ? 1 : 0
            }
        }
        if !on { NSCursor.setHiddenUntilMouseMoves(true) }
    }
}

/// "Up next in 12s": the next episode, Play now, and a way to stay (skip-pill.tsx UpNextCard).
struct UpNextCard: View {
    let title: TitleRef
    let video: Video
    let leftMs: Int
    let countdownMs: Int?
    let play: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RemoteImage(video.thumbnail ?? title.backdrop, width: 148, height: 92)
                .frame(width: 148, height: 92)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(leftMs > 0 && countdownMs != nil ? tr("Up next in {s}s", ["s": Int((Double(leftMs) / 1000).rounded(.up))]) : tr("Up Next"))
                    .font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Text(tr("S{s} E{e}", ["s": video.season, "e": video.episode]) + " · \(video.label)")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 6).frame(maxHeight: 24)
                HStack(spacing: 8) {
                    Button(action: play) {
                        Label(tr("Play now"), systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12).frame(height: 28)
                            .foregroundStyle(.black)
                            .background(.white, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    Button(action: cancel) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .help(tr("Cancel autoplay"))
                }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(12)
        .frame(width: 360, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) {
            if let total = countdownMs, total > 0 {
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.85))
                        .frame(width: g.size.width * CGFloat(1 - Double(leftMs) / Double(total)), height: 3.5)
                }
                .frame(height: 3.5)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

/// Top and bottom bars over the picture: back and title, then the seek bar, times and buttons.
struct ControlsOverlay: View {
    let model: PlayerModel
    private var state: PlayerState { model.state }
    @State private var height: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            top
            Spacer()
            // A timeline runs left to right in every language.
            bottom.environment(\.layoutDirection, .leftToRight)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0; measure() }
    }

    /// What subtitles have to stay above while the controls are up.
    private func measure() {
        if height > 0 { model.coverShare = (bottomHeight + 28) / height }
    }

    private var top: some View {
        HStack(alignment: .center, spacing: 14) {
            Button { model.close() } label: {
                Image(systemName: "chevron.backward").font(.system(size: 16, weight: .semibold)).frame(width: 36, height: 36).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(tr("common.back"))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.request.title.name).font(.system(size: 17, weight: .semibold))
                if let line = subtitle { Text(line).font(Typeface.body).foregroundStyle(.white.opacity(0.7)) }
            }
            Spacer()
            Text(Date.now, format: .dateTime.hour().minute()).font(Typeface.body.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .padding(.bottom, 40)
        .background(LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.15), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var subtitle: String? {
        let r = model.request
        var parts: [String] = []
        if let se = seasonEpisode(r.title.id, r.title.isMovie ? nil : r.videoId) {
            let name = r.meta?.videos.first { $0.id == r.videoId }?.label
            parts.append(tr("S{s} E{e}", ["s": se.season, "e": se.episode]) + (name.map { " · \($0)" } ?? ""))
        }
        if let s = r.sourceLabel { parts.append(s) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var bottom: some View {
        VStack(spacing: 14) {
            SeekBar(model: model)
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { model.player.setMuted(!state.muted) } label: {
                        icon(state.muted || state.volume == 0 ? "speaker.slash.fill" : state.volume < 50 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
                    }
                    .buttonStyle(.plain)
                    Slider(value: Binding(get: { min(state.volume, 200) }, set: { model.player.setVolume($0) }), in: 0...200)
                        .frame(width: 96)
                        .controlSize(.small)
                        .tint(.white)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 22) {
                    Button { model.seek(by: -model.seekBack) } label: { icon(seekIcon("gobackward", model.seekBack)) }.buttonStyle(.plain)
                    Button { model.player.togglePause() } label: {
                        Image(systemName: state.paused ? "play.fill" : "pause.fill").font(.system(size: 28)).frame(width: 44, height: 44)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    Button { model.seek(by: model.seekForward) } label: { icon(seekIcon("goforward", model.seekForward)) }.buttonStyle(.plain)
                    if model.nextVideo != nil {
                        Button { model.playNext() } label: { icon("forward.end.fill") }
                            .buttonStyle(.plain)
                            .help(tr("Next episode"))
                    }
                }
                HStack(spacing: 14) {
                    trackMenu(.audio)
                    trackMenu(.sub)
                    speedMenu
                    Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { icon("arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { bottomHeight = $0; measure() }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .padding(.top, 60)
        .padding(.bottom, 28)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    /// The symbol with the step in it, where there is one for that many seconds.
    private func seekIcon(_ base: String, _ seconds: Double) -> String {
        [5, 10, 15, 30, 45, 60, 75, 90].contains(seconds) ? "\(base).\(Int(seconds))" : base
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18, weight: .medium)).frame(width: 32, height: 32).contentShape(Rectangle())
    }

    private func trackMenu(_ kind: Track.Kind) -> some View {
        let tracks = kind == .audio ? state.audioTracks : state.subtitleTracks
        return Menu {
            if kind == .sub {
                Toggle(tr("Off"), isOn: Binding(get: { !tracks.contains(where: \.selected) }, set: { _ in model.player.select(.sub, number: nil) }))
            }
            ForEach(tracks) { t in
                Toggle(trackName(t), isOn: Binding(get: { t.selected }, set: { _ in model.player.select(kind, number: t.number) }))
            }
        } label: {
            icon(kind == .audio ? "waveform" : "captions.bubble")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(tracks.isEmpty)
        .help(kind == .audio ? tr("Audio") : tr("Subtitles"))
    }

    private func trackName(_ t: Track) -> String {
        var parts: [String] = []
        let lang = langKey(t.lang)
        parts.append(lang == "und" ? (t.title ?? tr("Track {n}", ["n": t.number])) : langName(lang, in: Locale(identifier: Words.current.language)))
        if let title = t.title, lang != "und", !title.isEmpty, title.lowercased() != langName(lang, in: Locale(identifier: Words.current.language)).lowercased() { parts.append(title) }
        if let codec = t.codec { parts.append(codec.uppercased()) }
        if let ch = t.channels, t.kind == .audio { parts.append(TrackLabels.channelLabel(layout: nil, count: Double(ch))) }
        if t.forced { parts.append(tr("Forced")) }
        if t.external { parts.append(tr("External")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var speedMenu: some View {
        Menu {
            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { s in
                Toggle(s == 1 ? tr("Normal") : "\(s.formatted())×", isOn: Binding(get: { abs(state.speed - s) < 0.01 }, set: { _ in model.setSpeed(s) }))
            }
        } label: {
            Text(abs(state.speed - 1) < 0.01 ? "1×" : "\(state.speed.formatted())×")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .frame(minWidth: 32, minHeight: 32)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(tr("Speed"))
    }
}

/// The seek bar (seek-bar-visual.tsx): white fill, read-ahead behind it, and a notch at every
/// chapter, dark over what has played and light over what hasn't. Drag to scrub.
struct SeekBar: View {
    let model: PlayerModel
    @State private var hover: CGFloat?
    @State private var scrub: CGFloat?
    private var state: PlayerState { model.state }

    var body: some View {
        let duration = state.duration ?? 0
        let shown = scrub.map { $0 * duration } ?? state.position
        HStack(spacing: 14) {
            Text(clock(shown)).font(Typeface.small.monospacedDigit()).frame(minWidth: 44, alignment: .trailing)
            GeometryReader { g in
                let w = g.size.width
                let played = duration > 0 ? CGFloat(shown / duration) : 0
                let ahead = duration > 0 ? CGFloat(min(1, (state.position + state.bufferedAhead) / duration)) : 0
                let h: CGFloat = scrub != nil ? 10 : hover != nil ? 8 : 6
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white.opacity(0.35)).frame(width: w * ahead)
                    Capsule().fill(.white).frame(width: w * played)
                    ForEach(state.chapters.filter { $0.startMs > 0 }, id: \.startMs) { c in
                        let x = duration > 0 ? CGFloat(Double(c.startMs) / 1000 / duration) : 0
                        Rectangle()
                            .fill(x <= played ? Color.black.opacity(0.55) : Color.white.opacity(0.5))
                            .frame(width: 2)
                            .offset(x: w * x - 1)
                    }
                }
                .frame(height: h)
                .clipShape(Capsule())
                .overlay(alignment: .leading) {
                    Circle().fill(.white).frame(width: scrub != nil ? 22 : 16, height: scrub != nil ? 22 : 16)
                        .shadow(color: .black.opacity(0.4), radius: 3)
                        .offset(x: w * played - (scrub != nil ? 11 : 8))
                        .opacity(hover != nil || scrub != nil ? 1 : 0)
                }
                .overlay(alignment: .topLeading) {
                    if let at = hover ?? scrub, duration > 0 {
                        let seconds = Double(at) * duration
                        let chapter = state.chapters.last { Double($0.startMs) / 1000 <= seconds }?.title
                        VStack(spacing: 2) {
                            if let chapter, !chapter.isEmpty { Text(chapter).font(Typeface.small.weight(.semibold)) }
                            Text(clock(seconds)).font(Typeface.small.monospacedDigit())
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glassEffect(.regular, in: .rect(cornerRadius: 10))
                        .fixedSize()
                        // No width of its own, so it is centred on the pointer; kept off the window's edges.
                        .frame(width: 0)
                        .offset(x: min(max(w * at, 40), w - 40), y: chapter?.isEmpty == false ? -50 : -36)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hover = min(max(p.x / w, 0), 1)
                    case .ended: hover = nil
                    }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in scrub = min(max(v.location.x / w, 0), 1); model.activity() }
                    .onEnded { v in
                        let to = min(max(v.location.x / w, 0), 1)
                        if duration > 0 { model.player.seek(to: Double(to) * duration) }
                        scrub = nil
                    })
                .animation(Motion.quick, value: h)
                .animation(Motion.quick, value: hover == nil)
            }
            .frame(height: 22)
            Text(clock(duration)).font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.7)).frame(minWidth: 44, alignment: .leading)
        }
    }

    private func clock(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
