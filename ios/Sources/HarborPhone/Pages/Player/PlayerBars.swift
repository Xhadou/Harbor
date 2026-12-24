import HarborKit
import HarborPlayer
import SwiftUI

/// The controls over the film: glass at the corners and in the middle, the name and the line at its foot.
/// What ticks stands in views of its own: a menu loses the press when what holds it is drawn again.
struct PlayerBars: View {
    let model: PlayerModel
    let app: AppModel
    @Binding var cover: Double
    /// How far up Skip Intro or Up Next reach.
    let pills: CGFloat
    /// The whole screen, and how far up their foot reaches: known before they come, so they come up in their places.
    let room: CGSize
    @Binding var foot: CGFloat
    @State private var volume = PhoneVolume()
    /// A finger moves the line: all else makes room for the time over it.
    @State private var sliding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A panel lies over the right of them: they make do with the rest, and go on working beside it.
        let panel = model.panel != nil, wide = room.width - 72 - (panel ? PlayerPanel.width + 22 : 0)
        ZStack {
            VStack(spacing: 0) {
                HStack(alignment: .top) { leading; Spacer(minLength: 20); if !app.isKidOn, !panel { VolumePill(model: model, volume: volume).transition(.opacity) } }.opacity(sliding ? 0 : 1)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 20) { FilmName(model: model); Spacer(minLength: 0); if !panel { buttons.transition(.opacity) } }.opacity(sliding ? 0 : 1)
                    FilmLine(model: model, sliding: $sliding)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { foot = $0 + 14 }
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 14)
            middle(wide - 48).offset(x: aside, y: stands.middle).opacity(sliding ? 0 : 1)
        }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sliding)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: aside)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: stands)
        .background { if !app.isKidOn { VolumeAnchor(volume: volume).frame(width: 1, height: 1).accessibilityHidden(true) } }
        .padding(.leading, 36).padding(.trailing, panel ? PlayerPanel.width + 58 : 36)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.12), location: 0.32), .init(color: .black.opacity(0.12), location: 0.52),
                                   .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
        .onChange(of: stands.cover, initial: true) { cover = $1 }
        // Words over a running film grow only so far, as in the system's own player; panels and questions grow on.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The Up Next card and Skip Intro stand at the right of the buttons in the middle: on a narrow phone those give way.
    private var aside: CGFloat { model.upNextLeftMs != nil || model.activeSkip != nil ? min(0, room.width / 2 - 430) : 0 }

    private var stands: BarsRoom {
        let tracks = model.state.subtitleTracks, line = room.height * model.subtitleLook.size / 720
        // The rows at the top end where the buttons in the middle begin, on all but the narrowest phones.
        let free = model.panel == nil && room.width / 2 - 158 > 234 && room.width / 2 + 158 < room.width - 266
        var words = tracks.contains(where: \.selected) ? line * 2 : 0
        if words > 0, !model.secondOnTop, tracks.contains(where: \.second) { words = max(words, room.height * 0.08 + line * 2 * model.secondScale) }
        return BarsRoom(height: room.height, roof: free ? 20 : 80, foot: foot, pills: pills, words: words, low: model.lineFootAtRest * room.height)
    }

    private var leading: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                RoundButton("xmark", tr("Close")) { model.askToLeave() }
                HStack(spacing: 0) {
                    if model.player.windowPossible || PlayerModel.showsWindowButton {
                        BarIcon("pip.enter", tr("Picture-in-picture")) { model.pip.enter() }
                    }
                    BarIcon(model.fills ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", model.fills ? tr("Fit") : tr("Fill")) { model.fill(!model.fills); model.activity() }
                }
                .padding(.horizontal, 3).glassEffect(.regular.interactive(), in: .capsule)
            }
        }
    }

    /// Beside a panel on a small phone there is room for the middle one alone.
    private func middle(_ wide: CGFloat) -> some View {
        GlassEffectContainer(spacing: 20) {
            HStack(spacing: min(54, max(0, (wide - 208) / 2))) {
                if wide > 228 { SkipButton(model: model, forward: false) }
                PlayButton(model: model)
                if wide > 228 { SkipButton(model: model, forward: true) }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            BarIcon("captions.bubble", tr("Subtitles")) { model.open(.subtitles) }
            BarIcon("waveform", tr("Audio")) { model.open(.audio) }
            if model.hasEpisodes { BarIcon("rectangle.stack", tr("Episodes")) { model.open(.episodes) } }
            if model.kid { if model.request.hasOthers { BarIcon("arrow.trianglehead.swap", tr("Switch stream")) { model.open(.sources) } } } else { MoreMenu(model: model) }
        }
        .padding(.horizontal, 3).glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Where the buttons in the middle and the subtitles stand while the controls are up, so that nothing lies on
/// anything: the buttons halfway between the top row and the foot, and out of the way of two lines of subtitles.
struct BarsRoom: Equatable {
    var height: CGFloat
    /// How far up the buttons may go.
    var roof: CGFloat
    /// From the end of the screen up to the highest control there, and to what stands over those at the right.
    var foot: CGFloat, pills: CGFloat = 0
    /// Two lines of subtitles; 0 without any.
    var words: CGFloat = 0
    /// How far up the words stand by themselves.
    var low: CGFloat = 0

    static let gap: CGFloat = 8
    /// The lower edge of the top row, and half of Play.
    private static let top: CGFloat = 70, half: CGFloat = 42

    /// The share of the height, from below, that subtitles are kept out of.
    var cover: Double { height > 0 && foot > 0 ? (foot + Self.gap) / height : 0 }

    /// How far from the middle of the screen the buttons stand.
    var middle: CGFloat {
        guard height > 0, foot > 0 else { return 0 }
        var at = (Self.top + height - foot) / 2
        // The subtitles are lifted by one percent more than they have to be (SubtitleLook.clearance).
        let end = height - max(max(foot, pills) + Self.gap + height / 100, low), begin = end - words, reach = Self.half + Self.gap
        if words > 0, at + reach > begin, at - reach < end {
            let over = begin - reach, under = end + reach
            at = over >= roof + Self.half || under > height - foot - reach ? max(over, roof + Self.half) : under
        }
        return at - height / 2
    }
}

extension AppModel { fileprivate var isKidOn: Bool { active?.kid == true } }

extension PlayerModel {
    /// A simulator of an iPhone has no small window; the button is there to be looked at all the same.
    static var showsWindowButton: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
}

/// One sign in a capsule of glass.
struct BarIcon: View {
    let symbol: String
    let label: String
    let go: () -> Void
    init(_ symbol: String, _ label: String, go: @escaping () -> Void) { self.symbol = symbol; self.label = label; self.go = go }

    var body: some View {
        Button(action: go) { BarSign(symbol: symbol) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct BarSign: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).contentTransition(.symbolEffect(.replace))
            .frame(width: 48, height: 50).contentShape(.rect)
    }
}

private struct PlayButton: View {
    let model: PlayerModel
    var body: some View {
        let waits = model.state.buffering || model.state.seeking, resting = model.resting
        Button { model.resting ? model.run() : model.rest(); model.activity() } label: {
            ZStack {
                if waits { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                else { Image(systemName: resting ? "play.fill" : "pause.fill").font(.largeTitle).contentTransition(.symbolEffect(.replace)).transition(.opacity) }
            }
            .frame(width: 84, height: 84).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(resting ? tr("Play") : tr("Pause"))
    }
}

private struct SkipButton: View {
    let model: PlayerModel
    let forward: Bool
    @State private var turns = 0

    var body: some View {
        let n = Int(forward ? model.seekForward : model.seekBack), drawn = [5, 10, 15, 30, 45, 60, 75, 90].contains(n)
        Button {
            model.seek(by: Double(forward ? n : -n))
            Touch.light(); turns += 1
        } label: {
            Image(systemName: (forward ? "goforward" : "gobackward") + (drawn ? ".\(n)" : "")).font(.title.weight(.medium))
                .symbolEffect(.rotate.byLayer, options: .speed(2.4), value: turns)
                .frame(width: 62, height: 62).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(forward ? tr("Forward {n}s", ["n": n]) : tr("Back {n}s", ["n": n]))
    }
}

/// The phone's volume: drag along it, or press the speaker for none.
private struct VolumePill: View {
    let model: PlayerModel
    let volume: PhoneVolume
    @State private var from: Double?
    @GestureState private var touched = false

    var body: some View {
        let l = volume.level
        HStack(spacing: 5) {
            Button { volume.mute(); model.activity() } label: {
                Image(systemName: l == 0 ? "speaker.slash.fill" : l < 0.34 ? "speaker.wave.1.fill" : l < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
                    .font(.body.weight(.semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 50).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(l == 0 ? tr("Unmute") : tr("Mute"))
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.28))
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: g.size.width * l) }
                    .clipShape(.capsule).frame(height: from == nil ? 6 : 10).frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).updating($touched) { _, on, _ in on = true }.onChanged { v in
                        let start = from ?? volume.level
                        from = start
                        volume.set(start + v.translation.width / g.size.width)
                    })
                    // Also when the system takes the finger away.
                    .onChange(of: touched) { _, on in if !on { from = nil }; model.input.hold(.volume, on, model) }
                    .onDisappear { model.input.hold(.volume, false, model) }
            }
            .frame(width: 118, height: 50)
            .animation(Motion.quick, value: from == nil)
            .accessibilityElement().accessibilityLabel(tr("Volume")).accessibilityValue("\(Int((l * 100).rounded())) %")
            .accessibilityAdjustableAction { volume.set(l + ($0 == .increment ? 0.0625 : -0.0625)) }
        }
        .padding(.leading, 7).padding(.trailing, 20).glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// "S2 E4 · Woe's Hollow" over "Severance".
private struct FilmName: View {
    let model: PlayerModel
    var body: some View {
        let r = model.request
        VStack(alignment: .leading, spacing: 1) {
            if let n = r.numbers {
                Text(tr("S{s} E{e}", ["s": n.season, "e": n.episode]) + (r.episode.map { " · \($0.label)" } ?? "")).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            Text(r.title.name).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
            if !model.badges.isEmpty { Text(model.badges.joined(separator: " · ")).font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
        }
        .shadow(color: .black.opacity(0.4), radius: 6, y: 1)
        .accessibilityElement(children: .combine)
        .padding(.bottom, 6)
    }
}

/// Speed, the timer, chapters and another source.
private struct MoreMenu: View {
    let model: PlayerModel

    var body: some View {
        MenuSign(symbol: "ellipsis", label: tr("More"), items: items) { model.input.hold(.menu, $0, model) }.frame(width: 48, height: 50)
    }

    /// Made as it opens; what is used most stands nearest to the finger.
    private func items() -> [UIMenuElement] {
        let extras = model.extras, movie = model.request.title.isMovie, speed = model.speed, timer = model.sleep.pick, chapters = model.state.chapters
        func pick(_ title: String, on: Bool, _ go: @escaping () -> Void) -> UIAction { UIAction(title: title, state: on ? .on : .off) { _ in go() } }
        func time(_ title: String, _ p: SleepPick) -> UIAction { pick(title, on: timer == p) { model.sleep = p.timer } }
        func menu(_ title: String, _ now: String?, _ symbol: String, _ all: [UIMenuElement], one: Bool = true) -> UIMenu {
            UIMenu(title: title, subtitle: now, image: UIImage(systemName: symbol), options: one ? .singleSelection : [], children: all)
        }
        var out: [UIMenuElement] = [
            menu(tr("Playback speed"), speed == 1 ? tr("Normal") : speedText(speed), "gauge.with.dots.needle.67percent", extras.allSpeeds.map { s in pick(s == 1 ? tr("Normal") : speedText(s), on: s == speed) { model.setSpeed(s) } }),
            menu(tr("Sleep timer"), model.sleep.status(Date()), "moon", [time(tr("Off"), .off)] + extras.allSleepMinutes.map { time(SleepTimer.label(minutes: $0), .minutes($0)) }
                + [time(movie ? tr("End of film") : tr("End of episode"), .episodes(1))] + (movie ? [] : [time(tr("End of next episode"), .episodes(2))])),
        ]
        if chapters.count > 1 {
            out.append(menu(tr("Chapters"), nil, "list.bullet", chapters.enumerated().map { i, c in
                UIAction(title: c.title.isEmpty ? tr("Chapter {n}", ["n": i + 1]) : c.title, subtitle: clockText(Double(c.startMs) / 1000)) { _ in model.go(to: Double(c.startMs) / 1000) }
            }, one: false))
        }
        if model.request.hasOthers { out.append(UIAction(title: tr("Switch stream"), image: UIImage(systemName: "arrow.trianglehead.swap")) { _ in model.open(.sources) }) }
        return out.reversed()
    }
}

/// A sign that opens a menu of the system's and says when it is up and when it goes: SwiftUI's own `Menu` doesn't.
struct MenuSign: UIViewRepresentable {
    let symbol: String, label: String
    let items: () -> [UIMenuElement]
    let up: (Bool) -> Void

    func makeUIView(context: Context) -> Press {
        let b = Press(type: .system)
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: symbol)
        look.preferredSymbolConfigurationForImage = .init(textStyle: .body).applying(UIImage.SymbolConfiguration(weight: .semibold))
        look.baseForegroundColor = .white
        look.contentInsets = .zero
        b.configuration = look
        b.showsMenuAsPrimaryAction = true
        // As it is given: the system turns a menu over that opens upwards, and the chapters in it too.
        b.preferredMenuElementOrder = .fixed
        b.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak b] done in done(b?.items?() ?? []) }])
        return b
    }

    func updateUIView(_ b: Press, context: Context) { b.items = items; b.up = up; b.accessibilityLabel = label }

    static func dismantleUIView(_ b: Press, coordinator: ()) { b.tell(false) }

    final class Press: UIButton {
        var items: (() -> [UIMenuElement])?
        var up: ((Bool) -> Void)?
        private(set) var isUp = false

        func tell(_ now: Bool) {
            guard now != isUp else { return }
            isUp = now
            up?(now)
        }

        override func contextMenuInteraction(_ i: UIContextMenuInteraction, willDisplayMenuFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(i, willDisplayMenuFor: c, animator: animator)
            tell(true)
        }

        override func contextMenuInteraction(_ i: UIContextMenuInteraction, willEndFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(i, willEndFor: c, animator: animator)
            tell(false)
        }

        /// Taken off the screen with its menu open: nobody says that it went.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { tell(false) }
        }
    }
}

enum SleepPick: Hashable {
    case off, minutes(Int), episodes(Int)
    var timer: SleepTimer {
        switch self {
        case .off: .off
        case .minutes(let m): .at(Date().addingTimeInterval(Double(m) * 60), minutes: m)
        case .episodes(let n): .episodes(n)
        }
    }
}
extension SleepTimer {
    var pick: SleepPick {
        switch self {
        case .off: .off
        case .at(_, let m): .minutes(m)
        case .episodes(let n): .episodes(n)
        }
    }
}

// MARK: The line

/// How far the film is. A finger on it takes it along, with the time over the finger, and lets go there.
struct FilmLine: View {
    let model: PlayerModel
    @Binding var sliding: Bool
    @State private var from: Double?
    @GestureState private var touched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let s = model.state, of = s.duration ?? 0, at = model.scrubbing ?? s.position, share = of > 0 ? min(1, max(0, at / of)) : 0
        let ahead = of > 0 ? min(1, (s.position + s.bufferedAhead) / of) : 0
        VStack(spacing: 0) {
            GeometryReader { g in
                let w = g.size.width
                Capsule().fill(.white.opacity(0.26))
                    .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.24)).frame(width: w * ahead) }
                    .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: w * share) }
                    .clipShape(.capsule)
                    .frame(height: from == nil ? 7 : 12).frame(maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        if from != nil { bubble(at).fixedSize().frame(width: 0).offset(x: min(max(w * share, 44), w - 44), y: -34).transition(.opacity) }
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 4).updating($touched) { _, on, _ in on = true }.onChanged { v in
                        guard of > 0 else { return }
                        // From where the film is, not from where the finger came down: a touch moves nothing by itself.
                        let start = from ?? s.position
                        if from == nil { from = start; sliding = true; Touch.light() }
                        model.scrubbing = min(max(start + v.translation.width / w * of, 0), of)
                    }.onEnded { _ in
                        let to = model.scrubbing
                        letGo()
                        if let to { model.settle(at: to) }
                    })
                    // Taken away by the system, the finger moves nothing.
                    .onChange(of: touched) { _, on in if !on, from != nil { letGo(); model.scrubbing = nil }; model.input.hold(.line, on, model) }
                    .onDisappear { model.input.hold(.line, false, model) }
            }
            // Taller for a finger than it looks.
            .frame(height: 44).padding(.vertical, -6)
            HStack {
                Text(clockText(at))
                Spacer()
                Text("-" + clockText(max(0, of - at)))
            }
            .font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(.white.opacity(from == nil ? 0.75 : 1))
        }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: from == nil)
        .accessibilityElement().accessibilityLabel(tr("Timeline")).accessibilityValue(spoken(at) + " / " + spoken(of))
        .accessibilityAdjustableAction { model.seek(by: $0 == .increment ? model.seekForward : -model.seekBack) }
    }

    private func letGo() { from = nil; sliding = false }

    private func bubble(_ at: Double) -> some View {
        let name = chapter(at)
        return VStack(spacing: 0) {
            if let name { Text(name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).frame(maxWidth: 220) }
            Text(clockText(at)).font(.headline.monospacedDigit()).contentTransition(.identity)
        }
        .padding(.horizontal, 14).padding(.vertical, 7).glassEffect(.regular, in: .capsule)
        .frame(height: 36, alignment: .bottom)
    }

    private func chapter(_ at: Double) -> String? {
        let all = model.state.chapters
        guard all.contains(where: { $0.startMs > 0 }) else { return nil }
        return all.last { Double($0.startMs) / 1000 <= at }.flatMap { $0.title.isEmpty ? nil : $0.title }
    }

    private func spoken(_ s: Double) -> String { Duration.seconds(Int(s)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(Locale(identifier: Words.current.language))) }
}
