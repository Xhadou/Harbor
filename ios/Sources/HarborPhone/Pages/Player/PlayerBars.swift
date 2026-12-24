import HarborKit
import HarborPlayer
import SwiftUI

/// The controls over the film: glass at the corners and in the middle, the name and the line at its foot.
/// What ticks stands in views of its own: a menu loses the press when what holds it is drawn again.
struct PlayerBars: View {
    let model: PlayerModel
    let app: AppModel
    @Binding var cover: Double
    @State private var volume = PhoneVolume()
    @State private var room = CGSize.zero
    @State private var foot: CGFloat = 0
    /// A finger moves the line: all else makes room for the time over it.
    @State private var sliding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack(alignment: .top) { leading; Spacer(minLength: 20); if !app.isKidOn { VolumePill(model: model, volume: volume) } }.opacity(sliding ? 0 : 1)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 20) { FilmName(model: model); Spacer(minLength: 0); buttons }.opacity(sliding ? 0 : 1)
                    FilmLine(model: model, sliding: $sliding)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { foot = $0; measure() }
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 14)
            middle.offset(x: aside).opacity(sliding ? 0 : 1)
        }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: sliding)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: aside)
        .background { if !app.isKidOn { VolumeAnchor(volume: volume).frame(width: 1, height: 1).accessibilityHidden(true) } }
        .padding(.horizontal, 36)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.12), location: 0.32), .init(color: .black.opacity(0.12), location: 0.52),
                                   .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
        .background { Color.clear.onGeometryChange(for: CGSize.self, of: \.size) { room = $0; measure() } }
        // Words over a running film grow only so far, as in the system's own player; panels and questions grow on.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The Up Next card and Skip Intro stand at the right of the buttons in the middle: on a narrow phone those give way.
    private var aside: CGFloat { model.upNextLeftMs != nil || model.activeSkip != nil ? min(0, room.width / 2 - 430) : 0 }

    /// What subtitles have to stay above while the controls are up: with large words the buttons in the middle too.
    private func measure() {
        guard room.height > 0, foot > 0 else { return }
        let low = foot + 22, middle = room.height / 2
        cover = (low > middle - 62 ? middle + 50 : low) / room.height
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

    private var middle: some View {
        GlassEffectContainer(spacing: 20) {
            HStack(spacing: 54) {
                SkipButton(model: model, forward: false)
                PlayButton(model: model)
                SkipButton(model: model, forward: true)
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
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        let start = from ?? volume.level
                        from = start
                        volume.set(start + v.translation.width / g.size.width)
                        model.activity()
                    }.onEnded { _ in from = nil })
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
        let extras = model.extras, movie = model.request.title.isMovie
        Menu {
            Menu {
                Picker(tr("Playback speed"), selection: Binding { model.speed } set: { model.setSpeed($0) }) {
                    ForEach(extras.allSpeeds, id: \.self) { s in Text(s == 1 ? tr("Normal") : speedText(s)).tag(s) }
                }
            } label: { Label(tr("Playback speed"), systemImage: "gauge.with.dots.needle.67percent"); Text(model.speed == 1 ? tr("Normal") : speedText(model.speed)) }
            Menu {
                Picker(tr("Sleep timer"), selection: Binding { model.sleep.pick } set: { model.sleep = $0.timer }) {
                    Text(tr("Off")).tag(SleepPick.off)
                    ForEach(extras.allSleepMinutes, id: \.self) { Text(SleepTimer.label(minutes: $0)).tag(SleepPick.minutes($0)) }
                    Text(movie ? tr("End of film") : tr("End of episode")).tag(SleepPick.episodes(1))
                    if !movie { Text(tr("End of next episode")).tag(SleepPick.episodes(2)) }
                }
            } label: { Label(tr("Sleep timer"), systemImage: "moon"); if let s = model.sleep.status(Date()) { Text(s) } }
            let chapters = model.state.chapters
            if chapters.count > 1 {
                Menu {
                    ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
                        Button { model.go(to: Double(c.startMs) / 1000); model.activity() } label: { Text(c.title.isEmpty ? tr("Chapter {n}", ["n": i + 1]) : c.title); Text(clockText(Double(c.startMs) / 1000)) }
                    }
                } label: { Label(tr("Chapters"), systemImage: "list.bullet") }
            }
            if model.request.hasOthers { Button(tr("Switch stream"), systemImage: "arrow.trianglehead.swap") { model.open(.sources) } }
        } label: { BarSign(symbol: "ellipsis") }
        .buttonStyle(.plain).accessibilityLabel(tr("More"))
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
                    .gesture(DragGesture(minimumDistance: 4).onChanged { v in
                        guard of > 0 else { return }
                        // From where the film is, not from where the finger came down: a touch moves nothing by itself.
                        let start = from ?? s.position
                        if from == nil { from = start; sliding = true; Touch.light() }
                        model.scrubbing = min(max(start + v.translation.width / w * of, 0), of)
                        model.activity()
                    }.onEnded { _ in
                        from = nil; sliding = false
                        if let to = model.scrubbing { model.settle(at: to) }
                    })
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
