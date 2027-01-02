import HarborKit
import HarborPlayer
import SwiftUI

/// The controls over the film: glass at the corners and in the middle, the name and the line at its foot.
/// What ticks stands in views of its own: a menu loses the press when what holds it is drawn again.
struct PlayerBars: View {
    let model: PlayerModel
    let app: AppModel
    /// Where all of it stands: known before they come, so they come up in their places.
    let stands: BarsRoom
    /// How wide Skip Intro or Up Next are, where they stand beside the buttons at the foot.
    let beside: CGFloat
    @Binding var foot: BarsFoot
    /// iOS left the screen upright: the rows are nearer the sides, and clear of what the screen has at its top and foot.
    var upright = false
    @State private var volume = PhoneVolume()
    /// A finger moves the line: all else makes room for the time over it.
    @State private var sliding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A panel lies over the right of them: they make do with the rest, and go on working beside it.
        let panel = model.panel != nil
        ZStack {
            VStack(spacing: 0) {
                HStack(alignment: .top) { leading; Spacer(minLength: 20); if !app.isKidOn, !panel { VolumePill(model: model, volume: volume).transition(.opacity) } }.opacity(sliding ? 0 : 1)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 20) { FilmName(model: model); Spacer(minLength: stands.inRow ? beside + 12 : 0); if !panel { buttons.onGeometryChange(for: CGFloat.self, of: \.size.width) { foot.buttons = $0 }.transition(.opacity) } }.opacity(sliding ? 0 : 1)
                    FilmLine(model: model, sliding: $sliding).onGeometryChange(for: CGFloat.self, of: \.size.height) { foot.row = $0 + 6 + Self.low }
                }
                .onGeometryChange(for: BarsFoot.self) { [panel] in BarsFoot(height: $0.size.height + Self.low, beside: panel) } action: { foot.height = $0.height; foot.beside = $0.beside }
            }
            .padding(.leading, side).padding(.trailing, panel ? PlayerPanel.width + 82 : side)
            .padding(.top, upright ? max(20, System.window?.safeAreaInsets.top ?? 0) : 20).padding(.bottom, upright ? max(Self.low, System.window?.safeAreaInsets.bottom ?? 0) : Self.low)
            if stands.play > 0 { middle.position(stands.at).opacity(sliding ? 0 : 1).transition(.opacity) }
        }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sliding)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: stands)
        .background { if !app.isKidOn { VolumeAnchor(volume: volume).frame(width: 1, height: 1).accessibilityHidden(true) } }
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.12), location: 0.32), .init(color: .black.opacity(0.12), location: 0.52),
                                   .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
        // Words over a running film grow only so far, as in the system's own player; panels and questions grow on.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private static let low: CGFloat = 14
    private var side: CGFloat { upright ? 12 : 60 }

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

    /// Where there is no room for three, the middle one stands alone.
    private var middle: some View {
        GlassEffectContainer(spacing: 20) {
            HStack(spacing: stands.gap) {
                if stands.skip > 0 { SkipButton(model: model, forward: false, size: stands.skip) }
                PlayButton(model: model, size: stands.play)
                if stands.skip > 0 { SkipButton(model: model, forward: true, size: stands.skip) }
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

extension AppModel { var isKidOn: Bool { active?.kid == true } }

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
    let size: CGFloat
    var body: some View {
        let waits = model.state.buffering || model.state.seeking, resting = model.resting
        Button { model.resting ? model.run() : model.rest(); model.activity() } label: {
            ZStack {
                if waits { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                else { Image(systemName: resting ? "play.fill" : "pause.fill").font(.largeTitle).contentTransition(.symbolEffect(.replace)).transition(.opacity) }
            }
            .scaleEffect(size / 84).frame(width: size, height: size).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(resting ? tr("Play") : tr("Pause"))
    }
}

private struct SkipButton: View {
    let model: PlayerModel
    let forward: Bool
    let size: CGFloat
    @State private var turns = 0

    var body: some View {
        let n = Int(forward ? model.seekForward : model.seekBack), drawn = [5, 10, 15, 30, 45, 60, 75, 90].contains(n)
        Button {
            model.seek(by: Double(forward ? n : -n))
            Touch.light(); turns += 1
        } label: {
            Image(systemName: (forward ? "goforward" : "gobackward") + (drawn ? ".\(n)" : "")).font(.title.weight(.medium))
                .symbolEffect(.rotate.byLayer, options: .speed(2.4), value: turns)
                .scaleEffect(size / 62).frame(width: size, height: size).contentShape(.circle)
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

/// "S2 E4 · Woe's Hollow", and under it the film's own lettering or its name; beside that, where there is room, what the picture and the sound are.
struct FilmName: View {
    let model: PlayerModel
    /// While the film is on its way: without its marks, and the name waits for the lettering instead of turning into it.
    var alone = false
    @State private var logo: CGImage?
    @State private var asked = false
    private var address: String? { model.app?.flag("playerTitleLogo") == true ? model.request.title.logoArt ?? model.request.meta?.logo : nil }

    var body: some View {
        let r = model.request, marks = alone ? [] : QualityMark.brief(model.badges)
        VStack(alignment: .leading, spacing: logo == nil ? 3 : 8) {
            if let n = r.numbers {
                Text(tr("S{s} E{e}", ["s": n.season, "e": n.episode]) + (r.episode.map { " · \($0.label)" } ?? "")).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            ViewThatFits(in: .horizontal) {
                if !marks.isEmpty { HStack(alignment: .bottom, spacing: 18) { name; QualityMarks(marks: marks, height: 14).opacity(0.8).padding(.bottom, logo == nil ? 4 : 0) } }
                name
            }
        }
        .animation(Motion.quick, value: marks)
        .shadow(color: .black.opacity(0.4), radius: 6, y: 1)
        .accessibilityElement(children: .combine)
        .padding(.bottom, 6)
        .task(id: address) {
            if let address, let here = ImageCache.shared.cached(address, pixels: ImageCache.bucket(720)) { logo = LogoCut.cut(here, at: address); return }
            let found = if let address { await ImageCache.shared.image(address, pixels: ImageCache.bucket(720)) } else { CGImage?.none }
            let cut = found.map { LogoCut.cut($0, at: address ?? "") }
            if !Task.isCancelled { withAnimation(Motion.quick) { logo = cut; asked = true } }
        }
    }

    @ViewBuilder private var name: some View {
        if let logo {
            let size = LogoCut.size(logo, area: 7_400, within: CGSize(width: 220, height: 58))
            Image(decorative: logo, scale: 1).resizable().interpolation(.high).renderingMode(LogoTone.isBlack(logo, at: address ?? "") ? .template : .original).foregroundStyle(.white)
                .frame(width: size.width, height: size.height).accessibilityHidden(false).accessibilityLabel(model.request.title.name).transition(.opacity)
        } else { Text(model.request.title.name).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.8).opacity(alone && !asked ? 0 : 1).transition(.opacity) }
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
                        if from != nil {
                            // Its foot stays where it is, however tall it grows.
                            let half = pictured ? LinePicture.size.width / 2 : 44
                            Color.clear.frame(width: 0, height: 0)
                                .overlay(alignment: .bottom) { VStack(spacing: 8) { if pictured { LinePicture(model: model, at: at) }; bubble(at) }.fixedSize() }
                                .offset(x: min(max(w * share, half), w - half), y: 2)
                                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                        }
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 4).updating($touched) { _, on, _ in on = true }.onChanged { v in
                        guard of > 0, model.input.barsUp else { return }
                        // From where the film is, not from where the finger came down: a touch moves nothing by itself.
                        let start = from ?? s.position
                        if from == nil { from = start; sliding = true; Touch.light() }
                        let to = min(max(start + v.translation.width / w * of, 0), of)
                        model.scrubbing = to
                        model.seekPictures.look(to)
                    }.onEnded { _ in
                        let to = model.scrubbing
                        letGo()
                        if let to, model.input.barsUp { model.settle(at: to) } else { model.scrubbing = nil }
                    })
                    // Taken away by the system, the finger moves nothing.
                    .onChange(of: touched) { _, on in if !on, from != nil { letGo(); model.scrubbing = nil }; model.input.hold(.line, on, model) }
                    .onDisappear { model.input.lineGone(model) }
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
        #if DEBUG || HARBOR_DEV
        .task { await slides() }
        #endif
        .accessibilityElement().accessibilityLabel(tr("Timeline")).accessibilityValue(spoken(at) + " / " + spoken(of))
        .accessibilityAdjustableAction { model.seek(by: $0 == .increment ? model.seekForward : -model.seekBack) }
    }

    private func letGo() { from = nil; sliding = false; model.seekPictures.rest() }

    #if DEBUG || HARBOR_DEV
    /// For test runs: `HARBOR_DEV_SLIDE` ("12:300,900,600") has a finger there, that many seconds after the line comes up,
    /// and goes to those seconds of the film, one after another.
    private func slides() async {
        guard let said = HarborEnvironment.current["HARBOR_DEV_SLIDE"]?.split(separator: ":"), said.count == 2, let after = Double(said[0]) else { return }
        model.input.hold(.line, true, model)
        try? await Task.sleep(for: .seconds(after))
        var at = model.state.position
        from = at; sliding = true
        for to in said[1].split(separator: ",").compactMap({ Double($0) }) {
            for _ in 0..<40 {
                at += (to - at) / 6
                model.scrubbing = at
                model.seekPictures.look(at)
                try? await Task.sleep(for: .milliseconds(16))
            }
            try? await Task.sleep(for: .seconds(4))
        }
        letGo()
        model.settle(at: at)
        model.input.hold(.line, false, model)
    }
    #endif

    private var pictured: Bool { model.seekPictures.shows }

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
