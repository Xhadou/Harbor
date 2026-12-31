import HarborKit
import HarborPlayer
import SwiftUI

extension EnvironmentValues {
    /// False while the controls are only clear, not gone: what follows the film holds still then.
    @Entry var barsShown = true
}

/// What was last shown of something that changes with every frame. While hidden the live value isn't read,
/// so nothing is drawn again for it.
final class LastShown<Value> {
    private var value: Value?
    func callAsFunction(_ shown: Bool, _ live: () -> Value) -> Value {
        if !shown, let value { return value }
        let now = live()
        value = now
        return now
    }
}

/// Where each control stands, so a panel can grow out of the button that opened it.
struct ControlPlaces: PreferenceKey {
    static let defaultValue: [PlayerLayout.Control: Anchor<CGRect>] = [:]
    static func reduce(value: inout [PlayerLayout.Control: Anchor<CGRect>], nextValue: () -> [PlayerLayout.Control: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension VerticalAlignment {
    private enum TopLine: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { min(d[VerticalAlignment.center], 22) } }
    /// The window's own buttons stand on it: what is taller than one of the bar's grows downwards from there.
    static let topLine = VerticalAlignment(TopLine.self)
}

extension EnvironmentValues {
    /// The bars stand closer together: a narrow window.
    @Entry var barTight = false
}

/// A round button of the bars: 44 points, light under the pointer, a small give when pressed.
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
        @Environment(\.barTight) private var tight
        var body: some View {
            let size = tight ? (size * 0.78).rounded() : size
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
    @State private var lineHeight: CGFloat = 0
    /// The film's picture stands over the line, where the title is.
    @State private var looking = false
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        VStack(spacing: 0) {
            top
            Spacer()
            // A timeline runs left to right in every language.
            bottom.environment(\.layoutDirection, .leftToRight)
        }
        .foregroundStyle(.white)
        .environment(\.spotKeys, model.steersPlayer ? model.spots : nil)
        .onGeometryChange(for: CGSize.self, of: \.size) { height = $0.height; width = $0.width; measure() }
    }

    /// What subtitles have to stay above while the controls are up.
    private func measure() {
        if height > 0 { model.coverShare = (bottomHeight + 20) / height }
        let low = lineHeight + 20, marks = marks.isEmpty ? low : low + 8 + marksHeight
        let now = BarHeights(left: bottomHeight + 20, right: model.layout.titleOverLine ? marks : max(marks, low))
        if now != model.bars { model.bars = now }
    }

    private var marks: [QualityMark] { model.layout.slot(of: .title) == nil ? [] : QualityMark.brief(model.badges) }
    private var marksHeight: CGFloat { 15 * (model.app?.scale("playerTitleScale") ?? 1) }

    private func slot(_ s: PlayerLayout.Slot, spacing: CGFloat = 4) -> some View {
        SlotRow(model: model, slot: s, spacing: spacing, width: width)
    }

    private var top: some View {
        // On the line of the window's own buttons and after them; in full screen those are away.
        let after = FullScreen.shared.isReal ? 12 : Chrome.afterLights - 4, turned = direction == .rightToLeft
        return HStack(alignment: .topLine, spacing: 14) {
            slot(.topLeft, spacing: 10)
            Spacer(minLength: 20)
            slot(.topRight, spacing: 10)
        }
        .padding(.leading, turned ? 12 : after).padding(.trailing, turned ? after : 28)
        .padding(.top, 8 + Chrome.shared.bar).padding(.bottom, 48)
        .background(LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            name
            line.onGeometryChange(for: CGFloat.self, of: \.size.height) { lineHeight = $0; measure() }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { bottomHeight = $0; measure() }
        .onChange(of: marks.isEmpty) { measure() }
        .padding(.horizontal, 28)
        .padding(.top, 60).padding(.bottom, 20)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    /// The title at the left and what the picture and the sound are at the right, just over the line.
    private var name: some View {
        let titled = model.layout.titleOverLine
        return ZStack {
            if titled || !marks.isEmpty {
                HStack(alignment: .bottom, spacing: 24) {
                    if titled { SlotRow(model: model, slot: .topLeft, spacing: 0, width: width, title: true).environment(\.layoutDirection, direction) }
                    Spacer(minLength: 0)
                    if !marks.isEmpty {
                        QualityMarks(marks: marks, height: marksHeight).opacity(0.8).shadow(color: .black.opacity(0.4), radius: 6, y: 1).transition(.opacity)
                    }
                }
                .padding(.bottom, 2)
            }
        }
        .opacity(looking ? 0 : 1).allowsHitTesting(!looking)
        .animation(Motion.quick, value: looking)
        .animation(Motion.quick, value: marks)
    }

    private var line: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                slot(.seekLeading, spacing: 8)
                if model.tools.editing, model.tools.scene == .live { PosedLiveBar() } else if let live = model.live, model.request.isLive { LiveBar(model: model, seat: live) } else if model.request.isLive { Spacer() } else { SeekBar(model: model, looking: $looking).allowsHitTesting(!model.tools.editing) }
                if let live = model.live, !model.tools.editing { LiveButtons(model: model, seat: live) }
                slot(.seekTrailing, spacing: 8)
            }
            // In a narrow window they stand closer; more than there is room for even then move sideways.
            ViewThatFits(in: .horizontal) {
                buttons(tight: false)
                buttons(tight: true)
                ScrollView(.horizontal) { buttons(tight: true) }.scrollIndicators(.never).scrollClipDisabled()
            }
        }
    }

    private func buttons(tight: Bool) -> some View {
        HStack(spacing: tight ? 6 : 12) {
            slot(.bottomLeft, spacing: tight ? 0 : 4).frame(maxWidth: .infinity, alignment: .leading)
            slot(.bottomCenter, spacing: tight ? 2 : 6)
            HStack(spacing: tight ? 2 : 6) {
                if let home = model.request.home, !model.casting, !model.tools.editing { HomeQualityMenu(model: model, home: home) }
                slot(.bottomRight, spacing: tight ? 0 : 4)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .environment(\.barTight, tight)
    }
}

/// The controls of one place. While the layout is being edited they are dragged from here to there.
private struct SlotRow: View {
    let model: PlayerModel
    let slot: PlayerLayout.Slot
    let spacing: CGFloat
    let width: CGFloat
    /// The title alone, which is kept in the top left place but stands over the line.
    var title = false
    @State private var aimed = false
    private var level: VerticalAlignment { slot == .topLeft || slot == .topRight ? .topLine : .center }

    var body: some View {
        let list = model.layout[slot].filter { slot != .topLeft || ($0 == .title) == title }.filter { model.tools.editing ? $0.stands(in: model.tools.scene) : shows($0) }
        HStack(alignment: level, spacing: spacing) {
            ForEach(list, id: \.self) { c in
                if model.tools.editing { EditableControl(model: model, control: c, slot: slot, width: width) } else { ControlView(model: model, control: c, width: width) }
            }
            if model.tools.editing, list.isEmpty {
                Text(tr("Drop here")).font(Typeface.small).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 14).frame(height: 44)
            }
        }
        .padding(model.tools.editing ? 4 : 0)
        .background { if model.tools.editing { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(aimed ? 0.24 : 0.08)) } }
        .dropDestination(for: String.self) { items, _ in
            guard model.tools.editing, let c = items.first.flatMap(PlayerLayout.Control.init(rawValue:)) else { return false }
            guard !title || c == .title else { return false }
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
    var width: CGFloat = 0
    @State private var aimed = false

    var body: some View {
        ControlView(model: model, control: control, width: width)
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
            .panelMenu {
                if control.canHide { Button(tr("Hide")) { withAnimation(Motion.quick) { model.layout.move(control, to: nil) } } }
            }
            .help(tr(control.label))
    }
}

/// One control of the bars.
struct ControlView: View {
    let model: PlayerModel
    let control: PlayerLayout.Control
    /// Of the bars: a wide one has room for words.
    var width: CGFloat = 0
    @Environment(\.barTight) private var tight
    private var state: PlayerState { model.state }
    private var tools: PlayerTools { model.tools }
    @Environment(\.barsShown) private var barsShown
    @State private var shownAt = LastShown<Double>()

    var body: some View {
        content.anchorPreference(key: ControlPlaces.self, value: .bounds) { [control: $0] }
            .spot(control.rawValue, on: control.steered && !tools.editing, radius: 24) { press() }
    }

    /// Return on it, where the arrow keys move from control to control.
    private func press() {
        switch control {
        case .back: model.askToLeave()
        case .volume: model.perform(.mute)
        case .previous: if model.canStep(-1) { model.step(-1) }
        case .next: if model.canStep(1) { model.step(1) }
        case .seekBack: model.perform(.seekBack)
        case .seekForward: model.perform(.seekForward)
        case .play: model.togglePause()
        case .sources: tools.toggle(.sources, from: control)
        case .audio: tools.toggle(.audio, from: control)
        case .subtitles: tools.toggle(.subtitles, from: control)
        case .speed: tools.toggle(.speed, from: control)
        case .chapters: tools.toggle(.chapters, from: control)
        case .picture: tools.toggle(.picture, from: control)
        case .shaders: tools.toggle(.shaders, from: control)
        case .cast: tools.toggle(.cast, from: control)
        case .more: tools.toggle(.more, from: control)
        case .hdr: model.toggleHDR()
        case .screenshot: model.screenshot()
        case .download: model.downloadPressed()
        case .pip: model.togglePictureInPicture()
        case .fullScreen: FullScreen.shared.toggle()
        case .title, .clock, .elapsed, .remaining: break
        }
    }

    @ViewBuilder private var content: some View {
        switch control {
        case .back:
            Button { model.askToLeave() } label: { BarIcon(model: model, control: .back, symbol: "chevron.backward", size: 19, weight: .semibold) }
                .buttonStyle(BarButton()).help(tr("common.back"))
        case .title: if let app = model.app { PlayerTitle(model: model, app: app) }
        case .clock:
            FilmClock(look: model.extras.clock) { now in
                model.request.isLive ? nil : ClockLook.end(from: now, duration: state.duration ?? 0, position: shownAt(barsShown) { model.at }, speed: model.speed)
            }
        case .elapsed: TimeText(model: model, end: false)
        case .remaining: TimeText(model: model, end: true)
        case .volume: VolumeControl(model: model, track: width > 0 && width < 800 ? 76 : 128)
        case .previous: button("backward.end.fill", model.live == nil ? tr("Previous episode") : tr("Channel up"), size: 17, on: model.tools.editing || model.canStep(-1), word: tr("Previous")) { model.step(-1) }
        case .next: button("forward.end.fill", model.nextWord, size: 17, on: model.tools.editing || model.canStep(1), word: tr("Next")) { model.step(1) }
        case .seekBack: SeekStepControl(model: model, back: true)
        case .seekForward: SeekStepControl(model: model, back: false)
        case .play:
            let resting = model.pose(.play).map { $0 == "paused" } ?? model.resting
            Button { model.togglePause() } label: {
                BarIcon(model: model, control: .play, state: resting ? "paused" : "playing", symbol: resting ? "play.fill" : "pause.fill", size: 30, weight: .regular)
            }
            .buttonStyle(BarButton(size: 56))
            .help(resting ? tr("Play") : tr("Pause"))
        case .sources: panel(.sources, "arrow.trianglehead.swap", tr("Switch stream"))
        case .audio: panel(.audio, "waveform", tr("Audio"))
        case .subtitles: panel(.subtitles, state.subtitleTracks.contains(where: \.selected) ? "captions.bubble.fill" : "captions.bubble", tr("Subtitles")).overlay(alignment: .topTrailing) { SubtitleDot(model: model) }
        case .speed: speed
        case .chapters: panel(.chapters, "list.bullet.indent", tr("Chapters"))
        case .picture: panel(.picture, "slider.horizontal.3", tr("Picture"))
        case .shaders: panel(.shaders, "sparkles", tr("Shaders"))
        case .hdr: button(model.extras.hdrToSdr ? "sun.min" : "sun.max.fill", model.extras.hdrToSdr ? tr("HDR to SDR: On") : tr("HDR to SDR: Off"), size: 19) { model.toggleHDR() }
        case .screenshot: button("camera", tr("Screenshot"), size: 18) { model.screenshot() }
        case .download: DownloadControl(model: model)
        case .cast: panel(.cast, "airplayvideo", tr("Cast"), lit: model.pose(.cast).map { $0 == "connected" } ?? model.casting)
        case .pip:
            let on = model.pose(.pip).map { $0 == "active" } ?? model.pip.on
            button(on ? "pip.exit" : "pip.enter", tr("Picture-in-picture"), size: 18, state: on ? "active" : "inactive") { model.togglePictureInPicture() }
        case .more: panel(.more, "ellipsis", tr("More")).overlay { MoreSign(model: model) }
        case .fullScreen:
            let full = model.pose(.fullScreen).map { $0 == "fullscreen" } ?? PlayerModel.isFullScreen
            button(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", full ? tr("Exit fullscreen") : tr("Fullscreen"), size: 17, state: full ? "fullscreen" : "windowed") {
                FullScreen.shared.toggle()
            }
        }
    }

    private func button(_ icon: String, _ label: String, size points: CGFloat, on: Bool = true, state: String? = nil, word: String? = nil, action: @escaping () -> Void) -> some View {
        let size = model.layout.sizes[control] ?? .auto
        let said = !tight && model.live == nil && (size == .full || (size == .auto && width >= 1300)) ? word : nil
        return Button(action: action) {
            HStack(spacing: 7) {
                if control == .next, let said { Text(said) }
                BarIcon(model: model, control: control, state: state, symbol: icon, size: points)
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
            HStack(spacing: 5) {
                if model.sleep == .off || model.speed != 1 { Text(speedText(model.speed)).font(.system(size: 14, weight: .semibold).monospacedDigit()) }
                if model.sleep != .off {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        HStack(spacing: 3) {
                            Image(systemName: "moon.fill").font(.system(size: 11))
                            Text(model.sleep.short(t.date) ?? "").font(.system(size: 12, weight: .bold).monospacedDigit())
                        }
                    }
                }
            }
            .fixedSize().padding(.horizontal, model.sleep == .off ? 0 : 11)
        }
        .buttonStyle(BarButton(lit: tools.panel == .speed))
        .help(tr("Speed & sleep"))
    }
}

/// Subtitles are on (subtitle-menu.tsx).
private struct SubtitleDot: View {
    let model: PlayerModel
    var body: some View {
        let on = model.extras.subtitleDot && model.state.subtitleTracks.contains(where: \.selected)
        Circle().fill(Color(red: 0.2, green: 0.83, blue: 0.6)).frame(width: 6, height: 6)
            .padding(9).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.4)
            .animation(Motion.quick, value: on)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The time at either end of the bar; the one at the end changes between length and time left.
private struct TimeText: View {
    let model: PlayerModel
    let end: Bool
    @Environment(\.barsShown) private var barsShown
    @State private var shownAt = LastShown<Double>()

    var body: some View {
        let s = model.state, d = s.duration ?? 0, at = model.scrubbing ?? shownAt(barsShown) { model.at }
        let text = !end ? clockText(at)
            : model.layout.timeFormat == .remaining ? "-" + clockText(d - at)
            : model.layout.timeFormat == .elapsedOnly ? "" : clockText(d)
        Text(text)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.9))
            .frame(minWidth: 46, alignment: model.layout.isBeside(end ? .remaining : .elapsed) ? (end ? .trailing : .leading) : .center)
            .contentShape(Rectangle())
            .onTapGesture { if end, !model.tools.editing { model.layout.timeFormat = model.layout.timeFormat == .remaining ? .startEnd : .remaining } }
            .help(!end ? "" : model.layout.timeFormat == .remaining ? tr("Show total length") : tr("Show time left"))
            .overlay(alignment: .trailing) {
                if end, model.hereAlready >= 0.999, !text.isEmpty {
                    Circle().fill(Color(hex: 0x22C55E)).frame(width: 7, height: 7).offset(x: 13).help(tr("Cached")).accessibilityLabel(tr("Cached")).transition(.opacity)
                }
            }
    }
}

/// The seek bar: drawn as the viewer has it, a notch at every chapter when they want them, and the
/// film's own picture over the pointer. Drag to scrub.
struct SeekBar: View {
    let model: PlayerModel
    /// The card with the film's picture is up, over what stands above the line.
    var looking: Binding<Bool> = .constant(false)
    @State private var hover: CGFloat?
    @State private var scrub: CGFloat?
    private var state: PlayerState { model.state }
    @Environment(\.barsShown) private var barsShown
    @State private var shownFilm = LastShown<(at: Double, read: Double)>()

    var body: some View {
        let duration = state.duration ?? 0
        GeometryReader { g in
            let w = g.size.width
            let film = shownFilm(barsShown) { (at: model.at, read: model.at + (model.cast.onScreen ? 0 : state.bufferedAhead)) }
            let played = duration > 0 ? CGFloat((model.scrubbing ?? film.at) / duration) : 0
            // A torrent's grey is what is here of the file; once that is all of it, there is nothing to say.
            let read = duration > 0 ? min(1, film.read / duration) : 0
            let ahead = model.hereAlready >= 0.999 ? 0 : CGFloat(max(read, model.hereAlready))
            let look = model.extras.seekLook, h = look.height(hovered: hover != nil, dragged: scrub != nil)
            SeekTrack(look: look, played: played, ahead: ahead, hovered: hover != nil, dragged: scrub != nil) { w, _ in ZStack(alignment: .leading) { marks(w: w, duration: duration, played: played) } }
            // Coming back into sight it is where the film is, not seen running there.
            .animation(nil, value: played)
            .animation(nil, value: ahead)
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
                    scrub = nil
                    if duration > 0 { model.settle(at: Double(min(max(v.location.x / w, 0), 1)) * duration) { scrub == nil } } else { model.scrubbing = nil }
                })
            .animation(Motion.quick, value: hover == nil)
        }
        .frame(height: 24)
        .onChange(of: state.duration ?? 0 > 0 && (scrub != nil || hover != nil)) { _, on in looking.wrappedValue = on }
    }

    private func preview(_ at: CGFloat?, _ duration: Double) { if let at, duration > 0 { model.seekPictures.look(Double(at) * duration) } }

    @ViewBuilder private func marks(w: CGFloat, duration: Double, played: CGFloat) -> some View {
        if duration > 0 {
            ForEach(model.segments.filter { $0.endMs > $0.startMs }, id: \.key) { s in
                let from = min(max(CGFloat(Double(s.startMs) / 1000 / duration), 0), 1), to = min(CGFloat(Double(s.endMs) / 1000 / duration), 1)
                Capsule().fill(.white.opacity(0.45)).padding(.vertical, 1).frame(width: w * max(0.004, to - from)).offset(x: w * from).transition(.opacity)
            }
        }
        if model.extras.chapterMarks, duration > 0 {
            ForEach(state.chapters.filter { $0.startMs > 0 }, id: \.startMs) { c in
                let x = CGFloat(Double(c.startMs) / 1000 / duration)
                Rectangle().fill(x <= played ? Color.black.opacity(0.55) : Color.white.opacity(0.5)).frame(width: 2).offset(x: w * x - 1)
            }
        }
        ForEach(Array([state.loopStart, state.loopEnd].compactMap { $0 }.enumerated()), id: \.offset) { _, t in
            // Seen on the white part of the bar as on the dark one.
            if duration > 0 { Rectangle().fill(.white).frame(width: 3).padding(.horizontal, 2).background(.black.opacity(0.8)).offset(x: w * CGFloat(t / duration) - 3.5) }
        }
    }
}

/// What the pointer is over: the film's picture there, the chapter, the time.
private struct SeekCard: View {
    let model: PlayerModel
    let seconds: Double

    /// A chapter without a name goes by its number; a film in one piece has none worth naming.
    private var chapterName: String {
        let list = model.state.chapters
        guard list.contains(where: { $0.startMs > 0 }), let i = list.lastIndex(where: { Double($0.startMs) / 1000 <= seconds }) else { return "" }
        return list[i].title.isEmpty ? tr("Chapter {n}", ["n": i + 1]) : list[i].title
    }

    var body: some View {
        let chapter = chapterName
        VStack(spacing: 5) {
            if model.seekPictures.shows {
                // Until there is any picture of the film, the title's own.
                FilmBox(image: model.seekPictures.picture(near: seconds), size: CGSize(width: 192, height: 108), corner: 9) {
                    RemoteImage(model.request.title.backdrop ?? model.request.title.poster, width: 192, height: 108, atOnce: true)
                }
                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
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

/// How the download is doing, on More while its own button is in there.
private struct MoreSign: View {
    let model: PlayerModel
    var body: some View {
        if let d = model.download, model.layout.moreRows.contains(.download) {
            ZStack {
                if d.active { DownloadRing(ratio: d.ratio).padding(4) } else {
                    Circle().fill(d.status == .done ? Color(hex: 0x6EE7B7) : Color(hex: 0xFCA5A5)).frame(width: 7, height: 7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(8)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
