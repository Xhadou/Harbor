import HarborKit
import HarborPlayer
import SwiftUI

/// Where each control stands, so a panel can grow out of the button that opened it.
struct ControlPlaces: PreferenceKey {
    static let defaultValue: [PlayerLayout.Control: Anchor<CGRect>] = [:]
    static func reduce(value: inout [PlayerLayout.Control: Anchor<CGRect>], nextValue: () -> [PlayerLayout.Control: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// A round button of the bars: 48 points, light under the pointer, a small give when pressed.
struct BarButton: ButtonStyle {
    var size: CGFloat = 44
    var lit = false
    func makeBody(configuration: Configuration) -> some View { Shown(configuration: configuration, size: size, lit: lit) }

    private struct Shown: View {
        let configuration: Configuration
        let size: CGFloat
        let lit: Bool
        @State private var over = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .frame(minWidth: size, minHeight: size)
                .background(Capsule().fill(.white.opacity(lit ? 0.18 : over ? 0.1 : 0)))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
                .onHover { over = $0 }
                .animation(.easeOut(duration: 0.15), value: over)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}

/// The bars over the picture: what stands where comes from the viewer's layout (transport.tsx).
struct ControlsOverlay: View {
    let model: PlayerModel
    @State private var height: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    @State private var width: CGFloat = 1280

    var body: some View {
        VStack(spacing: 0) {
            top
            Spacer()
            // A timeline runs left to right in every language.
            bottom.environment(\.layoutDirection, .leftToRight)
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGSize.self, of: \.size) { height = $0.height; width = $0.width; measure() }
    }

    /// What subtitles have to stay above while the controls are up.
    private func measure() { if height > 0 { model.coverShare = (bottomHeight + 20) / height } }

    private func slot(_ s: PlayerLayout.Slot, spacing: CGFloat = 4) -> some View {
        SlotRow(model: model, slot: s, spacing: spacing, width: width)
    }

    private var top: some View {
        HStack(alignment: .center, spacing: 14) {
            slot(.topLeft, spacing: 10)
            Spacer(minLength: 20)
            slot(.topRight, spacing: 10)
        }
        // Clear of the window's own buttons.
        .padding(.leading, 20).padding(.trailing, 28)
        .padding(.top, 38).padding(.bottom, 48)
        .background(LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                slot(.seekLeading, spacing: 8)
                if let live = model.live, model.request.isLive { LiveBar(model: model, seat: live) } else if model.request.isLive { Spacer() } else { SeekBar(model: model) }
                if let live = model.live { LiveButtons(model: model, seat: live) }
                slot(.seekTrailing, spacing: 8)
            }
            // More controls than the window has room for: they move sideways instead of running out of it.
            ViewThatFits(in: .horizontal) {
                buttons
                ScrollView(.horizontal) { buttons }.scrollIndicators(.never).scrollClipDisabled()
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { bottomHeight = $0; measure() }
        .padding(.horizontal, 28)
        .padding(.top, 60).padding(.bottom, 20)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            slot(.bottomLeft).frame(maxWidth: .infinity, alignment: .leading)
            slot(.bottomCenter, spacing: 6)
            HStack(spacing: 6) {
                if let home = model.request.home, !model.casting, !model.tools.editing { HomeQualityMenu(model: model, home: home) }
                slot(.bottomRight)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// The controls of one place. While the layout is being edited they are dragged from here to there.
private struct SlotRow: View {
    let model: PlayerModel
    let slot: PlayerLayout.Slot
    let spacing: CGFloat
    let width: CGFloat
    @State private var aimed = false

    var body: some View {
        let list = model.layout[slot].filter { model.tools.editing || shows($0) }
        HStack(spacing: spacing) {
            ForEach(list, id: \.self) { c in
                if model.tools.editing { EditableControl(model: model, control: c, slot: slot) } else { ControlView(model: model, control: c) }
            }
            if model.tools.editing, list.isEmpty {
                Text(tr("Drop here")).font(Typeface.small).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 14).frame(height: 44)
            }
        }
        .padding(model.tools.editing ? 4 : 0)
        .background { if model.tools.editing { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(aimed ? 0.24 : 0.08)) } }
        .dropDestination(for: String.self) { items, _ in
            guard model.tools.editing, let c = items.first.flatMap(PlayerLayout.Control.init(rawValue:)) else { return false }
            withAnimation(Motion.quick) { model.layout.move(c, to: slot) }
            return true
        } isTargeted: { aimed = $0 && model.tools.editing }
        .animation(Motion.quick, value: aimed)
    }

    /// Controls with nothing to do for this film stay out of the way, and a narrow window keeps the main ones.
    private func shows(_ c: PlayerLayout.Control) -> Bool {
        let live = model.request.isLive
        return switch c {
        case .previous, .next: model.canStep(-1) || model.canStep(1)
        case .elapsed, .remaining: !live
        case .seekBack, .seekForward: !live
        case .sources: model.request.hasOthers
        case .subtitles: !live || !model.state.subtitleTracks.isEmpty
        case .speed: !live && width > 1000
        case .chapters: !model.state.chapters.isEmpty
        case .download: model.canDownload && width > 1000
        case .cast: model.canCast
        case .pip: !model.cast.onScreen
        case .hdr: model.state.isHDR
        case .clock: model.extras.clock.on && (PlayerModel.isFullScreen || model.extras.clock.windowed)
        default: true
        }
    }
}

struct EditableControl: View {
    let model: PlayerModel
    let control: PlayerLayout.Control
    let slot: PlayerLayout.Slot
    @State private var aimed = false

    var body: some View {
        ControlView(model: model, control: control)
            .allowsHitTesting(false)
            .frame(minWidth: 44, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(aimed || model.tools.editedControl == control ? 0.35 : 0.12)))
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(Motion.quick) { model.tools.editedControl = model.tools.editedControl == control ? nil : control } }
            .accessibilityElement().accessibilityLabel(tr(control.label)).accessibilityAddTraits(.isButton)
            .accessibilityAction { withAnimation(Motion.quick) { model.tools.editedControl = control } }
            .draggable(control.rawValue)
            .dropDestination(for: String.self) { items, _ in
                guard let c = items.first.flatMap(PlayerLayout.Control.init(rawValue:)) else { return false }
                withAnimation(Motion.quick) { model.layout.move(c, to: slot, before: control) }
                return true
            } isTargeted: { aimed = $0 }
            .contextMenu {
                if control.canHide { Button(tr("Hide")) { withAnimation(Motion.quick) { model.layout.move(control, to: nil) } } }
            }
            .help(tr(control.label))
    }
}

/// One control of the bars.
struct ControlView: View {
    let model: PlayerModel
    let control: PlayerLayout.Control
    private var state: PlayerState { model.state }
    private var tools: PlayerTools { model.tools }

    var body: some View {
        content.anchorPreference(key: ControlPlaces.self, value: .bounds) { [control: $0] }
    }

    @ViewBuilder private var content: some View {
        switch control {
        case .back:
            Button { model.askToLeave() } label: { BarIcon(model: model, control: .back, symbol: "chevron.backward", size: 19, weight: .semibold) }
                .buttonStyle(BarButton()).help(tr("common.back"))
        case .title: if let app = model.app { PlayerTitle(model: model, app: app) }
        case .clock:
            FilmClock(look: model.extras.clock) { now in
                model.request.isLive ? nil : ClockLook.end(from: now, duration: state.duration ?? 0, position: model.at, speed: model.speed)
            }
        case .elapsed: TimeText(model: model, end: false)
        case .remaining: TimeText(model: model, end: true)
        case .volume: VolumeControl(model: model)
        case .previous: button("backward.end.fill", model.live == nil ? tr("Previous episode") : tr("Channel up"), size: 17, on: model.canStep(-1), word: tr("Previous")) { model.step(-1) }
        case .next: button("forward.end.fill", model.live == nil ? tr("Next episode") : tr("Channel down"), size: 17, on: model.canStep(1), word: tr("Next")) { model.step(1) }
        case .seekBack: button(seekIcon("gobackward", model.seekBack), tr("Back {n}s", ["n": Int(model.seekBack)]), size: 21) { model.seek(by: -model.seekBack) }
        case .seekForward: button(seekIcon("goforward", model.seekForward), tr("Forward {n}s", ["n": Int(model.seekForward)]), size: 21) { model.seek(by: model.seekForward) }
        case .play:
            Button { model.togglePause() } label: {
                BarIcon(model: model, control: .play, state: model.resting ? "paused" : "playing", symbol: model.resting ? "play.fill" : "pause.fill", size: 30, weight: .regular)
            }
            .buttonStyle(BarButton(size: 56))
            .help(model.resting ? tr("Play") : tr("Pause"))
        case .sources: panel(.sources, "arrow.trianglehead.swap", tr("Switch stream"))
        case .audio: panel(.audio, "waveform", tr("Audio"))
        case .subtitles: panel(.subtitles, state.subtitleTracks.contains(where: \.selected) ? "captions.bubble.fill" : "captions.bubble", tr("Subtitles"))
        case .speed: speed
        case .chapters: panel(.chapters, "list.bullet.indent", tr("Chapters"))
        case .picture: panel(.picture, "slider.horizontal.3", tr("Picture"))
        case .shaders: panel(.shaders, "sparkles", tr("Shaders"))
        case .hdr: button(model.extras.hdrToSdr ? "sun.min" : "sun.max.fill", tr("HDR tone-mapping"), size: 19) { model.toggleHDR() }
        case .screenshot: button("camera", tr("Screenshot"), size: 18) { model.screenshot() }
        case .download: DownloadControl(model: model)
        case .cast: panel(.cast, "airplayvideo", tr("Cast"), lit: model.casting)
        case .pip: button("pip.enter", tr("Picture-in-picture"), size: 18, state: model.pip.on ? "active" : "inactive") { model.togglePictureInPicture() }
        case .more: panel(.more, "ellipsis", tr("More"))
        case .fullScreen:
            button(PlayerModel.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", tr("Fullscreen"), size: 17, state: PlayerModel.isFullScreen ? "fullscreen" : "windowed") {
                PlayerModel.window?.toggleFullScreen(nil)
            }
        }
    }

    private func button(_ icon: String, _ label: String, size: CGFloat, on: Bool = true, state: String? = nil, word: String? = nil, action: @escaping () -> Void) -> some View {
        let said = model.layout.sizes[control] == .full && model.live == nil ? word : nil
        return Button(action: action) {
            HStack(spacing: 7) {
                if control == .next, let said { Text(said) }
                BarIcon(model: model, control: control, state: state, symbol: icon, size: size)
                if control != .next, let said { Text(said) }
            }
            .font(.system(size: 14, weight: .semibold)).fixedSize()
            .padding(.horizontal, said == nil ? 0 : 13)
        }
            .buttonStyle(BarButton())
            .disabled(!on).opacity(on ? 1 : 0.35)
            .help(label).accessibilityLabel(label)
    }

    private func panel(_ p: PlayerTools.Panel, _ icon: String, _ label: String, lit: Bool = false) -> some View {
        Button { tools.toggle(p, from: control) } label: {
            BarIcon(model: model, control: control, state: control == .cast ? (lit ? "connected" : "idle") : nil, symbol: icon, size: 19)
        }
        .buttonStyle(BarButton(lit: lit || (tools.panel == p && tools.origin == control)))
        .help(label).accessibilityLabel(label)
    }

    private var speed: some View {
        Button { tools.toggle(.speed, from: .speed) } label: {
            HStack(spacing: 4) {
                if model.sleep != .off { Image(systemName: "moon.fill").font(.system(size: 11)) }
                Text(speedText(model.speed)).font(.system(size: 14, weight: .semibold).monospacedDigit())
            }
        }
        .buttonStyle(BarButton(lit: tools.panel == .speed))
        .help(tr("Playback speed"))
    }

    /// The symbol with the step in it, where there is one for that many seconds.
    private func seekIcon(_ base: String, _ seconds: Double) -> String {
        [5, 10, 15, 30, 45, 60, 75, 90].contains(seconds) ? "\(base).\(Int(seconds))" : base
    }
}

/// The time at either end of the bar; the one at the end changes between length and time left.
private struct TimeText: View {
    let model: PlayerModel
    let end: Bool

    var body: some View {
        let s = model.state, d = s.duration ?? 0, at = model.scrubbing ?? model.at
        let text = !end ? clockText(at)
            : model.layout.timeFormat == .remaining ? "-" + clockText(d - at)
            : model.layout.timeFormat == .elapsedOnly ? "" : clockText(d)
        Text(text)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.9))
            .frame(minWidth: 46, alignment: model.layout.isBeside(end ? .remaining : .elapsed) ? (end ? .trailing : .leading) : .center)
            .contentShape(Rectangle())
            .onTapGesture { if end, !model.tools.editing { model.layout.timeFormat = model.layout.timeFormat == .remaining ? .startEnd : .remaining } }
    }
}

/// The volume: a slider to 100 %, which grows its boosted part only once the volume is past that.
struct VolumeControl: View {
    let model: PlayerModel
    @State private var dragging = false
    @State private var near = false
    @State private var risen = false
    /// Fixed for the length of a drag, so the point under the pointer keeps its value.
    @State private var boosted = false
    private var state: PlayerState { model.state }
    private static let track: CGFloat = 104, normal: CGFloat = 0.64

    var body: some View {
        HStack(spacing: 4) {
            Button { model.setMuted(!state.muted); model.sayVolume() } label: {
                Image(systemName: Self.icon(state)).font(.system(size: 19, weight: .medium)).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(BarButton()).help(state.muted ? tr("Unmute") : tr("Mute"))
            .overlay(alignment: .bottom) {
                if model.layout.volumeStyle == .vertical, near || risen || dragging, !model.tools.editing {
                    slider(upright: true)
                        .padding(.vertical, 14).padding(.horizontal, 6)
                        .darkGlass(in: .capsule)
                        // The gap below it counts as being on it.
                        .padding(.bottom, 6).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            // The player around it hears nothing of moves in here.
                            if case .active = phase { risen = true; model.activity() } else { risen = false }
                        }
                        .offset(y: -44)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .onHover { near = $0 }
            switch model.layout.volumeStyle {
            case .slider: slider(upright: false)
            case .stepper:
                Button { model.volume(by: -5) } label: { Image(systemName: "minus").font(.system(size: 13, weight: .semibold)) }.buttonStyle(BarButton(size: 32))
                Text("\(Int(shown.rounded()))%").font(Typeface.small.monospacedDigit()).frame(width: 40)
                Button { model.volume(by: 5) } label: { Image(systemName: "plus").font(.system(size: 13, weight: .semibold)) }.buttonStyle(BarButton(size: 32))
            case .iconOnly, .vertical: EmptyView()
            }
        }
        .animation(Motion.quick, value: near || risen || dragging)
        .animation(Motion.quick, value: model.layout.volumeStyle)
    }

    static func icon(_ s: PlayerState) -> String {
        s.muted || s.volume == 0 ? "speaker.slash.fill" : s.volume < 34 ? "speaker.wave.1.fill" : s.volume < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    private var shown: Double { state.muted ? 0 : state.volume }

    private func slider(upright: Bool) -> some View {
        let most = model.extras.volumeMax
        let wide = dragging ? boosted : shown > 100.1
        let share = !wide ? min(shown / 100, 1) : shown <= 100 ? shown / 100 * Self.normal : Self.normal + (shown - 100) / (most - 100) * (1 - Self.normal)
        return ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.2))
            HStack(spacing: 0) {
                Rectangle().fill(.white).frame(width: Self.track * min(share, wide ? Self.normal : 1))
                if wide, share > Self.normal { Rectangle().fill(Color(hex: 0xF97316)).frame(width: Self.track * (share - Self.normal)) }
            }
            .clipShape(Capsule())
            Circle().fill(.white).frame(width: 12, height: 12).shadow(color: .black.opacity(0.4), radius: 2).offset(x: Self.track * share - 6)
        }
        .frame(width: Self.track, height: 5)
        .rotationEffect(.degrees(upright ? -90 : 0))
        .frame(width: upright ? 32 : Self.track, height: upright ? Self.track : 32)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !dragging { dragging = true; boosted = shown > 100.1 }
                let f = min(max(upright ? 1 - v.location.y / Self.track : v.location.x / Self.track, 0), 1)
                var to = !boosted ? f * 100 : f <= Self.normal ? f / Self.normal * 100 : 100 + (f - Self.normal) / (1 - Self.normal) * (most - 100)
                if abs(to - 100) < 5 { to = 100 } else if to < 3 { to = 0 }
                model.setVolume(to)
                model.activity()
            }
            .onEnded { _ in dragging = false })
        .accessibilityElement()
        .accessibilityLabel(tr("Volume"))
        .accessibilityValue("\(Int(shown.rounded()))%")
        .accessibilityAdjustableAction { model.volume(by: $0 == .increment ? 5 : -5) }
    }
}

/// The seek bar: drawn as the viewer has it, a notch at every chapter when they want them, and the
/// film's own picture over the pointer. Drag to scrub.
struct SeekBar: View {
    let model: PlayerModel
    @State private var hover: CGFloat?
    @State private var scrub: CGFloat?
    private var state: PlayerState { model.state }

    var body: some View {
        let duration = state.duration ?? 0
        GeometryReader { g in
            let w = g.size.width
            let played = duration > 0 ? CGFloat((model.scrubbing ?? model.at) / duration) : 0
            let ahead = duration > 0 ? CGFloat(min(1, (model.at + (model.cast.onScreen ? 0 : state.bufferedAhead)) / duration)) : 0
            let look = model.extras.seekLook, h = look.height(hovered: hover != nil, dragged: scrub != nil)
            SeekTrack(look: look, played: played, ahead: ahead, hovered: hover != nil, dragged: scrub != nil) { w, _ in ZStack(alignment: .leading) { marks(w: w, duration: duration, played: played) } }
            .frame(height: h)
            .overlay(alignment: .bottomLeading) {
                if let at = scrub ?? hover, duration > 0 {
                    SeekCard(model: model, seconds: Double(at) * duration)
                        // No width of its own, so it is centred on the pointer; kept off the window's edges.
                        .frame(width: 0)
                        .offset(x: min(max(w * at, 60), w - 60), y: -h - 12)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = min(max(p.x / w, 0), 1); preview(hover, duration); model.activity()
                case .ended: hover = nil; model.seekPictures.rest()
                }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let at = min(max(v.location.x / w, 0), 1)
                    scrub = at
                    model.scrubbing = Double(at) * duration
                    preview(at, duration)
                    model.activity()
                }
                .onEnded { v in
                    if duration > 0 { model.go(to: Double(min(max(v.location.x / w, 0), 1)) * duration) }
                    scrub = nil
                    // Until mpv says where it is, the bar stays where it was let go.
                    Task { try? await Task.sleep(for: .milliseconds(250)); if scrub == nil { model.scrubbing = nil } }
                })
            .animation(Motion.quick, value: hover == nil)
        }
        .frame(height: 24)
    }

    private func preview(_ at: CGFloat?, _ duration: Double) { if let at, duration > 0 { model.seekPictures.look(Double(at) * duration) } }

    @ViewBuilder private func marks(w: CGFloat, duration: Double, played: CGFloat) -> some View {
        if model.extras.chapterMarks, duration > 0 {
            ForEach(state.chapters.filter { $0.startMs > 0 }, id: \.startMs) { c in
                let x = CGFloat(Double(c.startMs) / 1000 / duration)
                Rectangle().fill(x <= played ? Color.black.opacity(0.55) : Color.white.opacity(0.5)).frame(width: 2).offset(x: w * x - 1)
            }
        }
        ForEach(Array([state.loopStart, state.loopEnd].compactMap { $0 }.enumerated()), id: \.offset) { _, t in
            if duration > 0 { Rectangle().fill(Theme.accent).frame(width: 3).offset(x: w * CGFloat(t / duration) - 1.5) }
        }
    }
}

/// What the pointer is over: the film's picture there, the chapter, the time.
private struct SeekCard: View {
    let model: PlayerModel
    let seconds: Double

    var body: some View {
        let chapter = model.state.chapters.last { Double($0.startMs) / 1000 <= seconds }?.title ?? ""
        VStack(spacing: 5) {
            if let picture = model.seekPictures.picture(near: seconds) {
                Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 192, height: 108)
                    .clipShape(.rect(cornerRadius: 9))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
            } else if model.seekPictures.shows {
                RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.55)).frame(width: 192, height: 108)
            }
            VStack(spacing: 1) {
                if !chapter.isEmpty { Text(chapter).font(Typeface.small.weight(.semibold)).lineLimit(1) }
                Text(clockText(seconds)).font(Typeface.small.weight(.medium).monospacedDigit())
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .darkGlass(in: .rect(cornerRadius: 9))
        }
        .fixedSize()
    }
}
