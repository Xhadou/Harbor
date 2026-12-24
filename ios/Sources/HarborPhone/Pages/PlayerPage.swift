import AVFoundation
import HarborKit
import PhonePlayer
import SwiftUI
import UIKit

/// Which ways up the app may be held: upright, and lying down only for a film.
@MainActor
public enum Orientation {
    public private(set) static var allowed: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait

    static func film(_ on: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        allowed = on ? .landscape : .portrait
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
            s.windows.forEach { $0.rootViewController?.topmost.setNeedsUpdateOfSupportedInterfaceOrientations() }
            s.requestGeometryUpdate(.iOS(interfaceOrientations: allowed)) { log.warning("not turned: \($0.localizedDescription, privacy: .public)") }
        }
    }
}

private extension UIViewController { var topmost: UIViewController { presentedViewController?.topmost ?? self } }

/// The moment iOS gives an app that was put away, handed back once.
@MainActor
private final class Turn {
    private var id = UIBackgroundTaskIdentifier.invalid
    func begin() { id = UIApplication.shared.beginBackgroundTask { self.end() } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

struct PlayerPage: View {
    let model: PhoneModel
    @State var play: Playing
    @State private var player = PhonePlayer()
    @State private var list = SourceList()
    /// The source on now, and those that didn't come up.
    @State private var on: ScoredStream?
    @State private var dead: Set<String> = []
    @State private var failed: String?
    @State private var controls = true
    @State private var touched = Date.now
    /// Where the finger holds the line, in seconds.
    @State private var held: Double?
    @State private var skipped: (by: Int, at: Date)?
    @State private var subtitles: [AddonSubtitle] = []
    /// The page lies as the film will.
    @State private var turned = UIDevice.current.userInterfaceIdiom != .phone
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    private var state: PlayerState { player.state }
    private var up: Bool { state.started }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PhoneVideo(player).ignoresSafeArea().opacity(up ? 1 : 0).animation(Motion.screen, value: up)
            if !up { waiting.transition(.opacity) }
            taps
            if controls || state.paused || failed != nil { chrome.transition(.opacity) }
            if let s = skipped { skip(s.by).transition(.opacity) }
            if up, state.buffering { ProgressView().controlSize(.large).tint(.white) }
        }
        .foregroundStyle(.white).tint(.white).environment(\.layoutDirection, .leftToRight)
        .animation(Motion.quick, value: controls).animation(Motion.quick, value: state.paused).animation(Motion.screen, value: up)
        .statusBarHidden(!controls && up).persistentSystemOverlays(controls ? .automatic : .hidden)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { if $0 { turned = true } }
        .task { await begin() }
        .task(id: touched) {
            try? await Task.sleep(for: .seconds(3.5 + max(0, touched.timeIntervalSinceNow)))
            if !Task.isCancelled, held == nil, up { controls = false }
        }
        .task {
            // Where it is, every quarter of a minute: a killed app loses no more than that.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled, !state.paused { save(resting: false) }
            }
        }
        .onChange(of: up) { _, up in if up { player.fit() } }
        .onChange(of: state.paused) { _, paused in if paused { save(resting: true) } }
        .onChange(of: state.error) { _, e in if e != nil { nextSource(e) } }
        .onChange(of: state.ended) { _, over in if over, up { close() } }
        .onChange(of: scene) { _, s in if s == .background { saveAway() } }
        .onAppear {
            Orientation.film(true)
            UIApplication.shared.isIdleTimerDisabled = true
            Self.sound(true)
        }
        .onDisappear {
            // Turning the phone takes the page away and brings it back: only a playback that is over ends here.
            guard model.playing?.id != play.id else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            let player = player
            Task { await player.close(); Self.sound(false) }
        }
    }

    /// Asking for the sound, or giving it back to the app that had it, can take a while.
    private static func sound(_ on: Bool) {
        Task.detached {
            let session = AVAudioSession.sharedInstance()
            if on { try? session.setCategory(.playback, mode: .moviePlayback) }
            try? session.setActive(on, options: on ? [] : .notifyOthersOnDeactivation)
        }
    }

    // MARK: Starting

    /// Runs again when the page comes back from a turn: what is there already stays.
    private func begin() async {
        // Opened only once the phone has turned, so the film is laid out for the page it gets.
        for _ in 0..<90 where !turned { try? await Task.sleep(for: .milliseconds(16)) }
        guard !Task.isCancelled else { return }
        if let s = play.source, on == nil { start(s) }
        let title = play.title
        guard !list.done else { return }
        async let page: Meta? = play.meta == nil && !title.isMovie ? try? await model.client.meta(model.addons, type: "series", id: title.id, name: title.name) : play.meta
        async let texts = model.client.subtitles(model.addons, type: title.isMovie ? "movie" : "series", id: play.videoId)
        // The other sources stand by even where one was picked: it may not come up.
        async let sources: Void = list.load(model, title: title, videoId: play.videoId)
        if play.source == nil {
            // What it was last played from starts the moment it is there; the best one waits a little for better.
            let since = ContinuousClock.now
            while on == nil, !Task.isCancelled {
                if let s = model.pick(list.found, for: play), list.done || isLast(s) || ContinuousClock.now - since > .seconds(4) { start(s); break }
                if list.done { failed = tr("No sources found"); break }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
        if let m = await page { play.meta = m; if play.episode == nil { play.episode = m.videos.first { $0.id == play.videoId } } }
        subtitles = await texts
        await sources
    }

    private func isLast(_ s: ScoredStream) -> Bool {
        guard let p = model.active, let last = model.sourceMemory.get(profile: p.syncId, title: play.title.id) else { return false }
        return s.link == last.url || last.bingeGroup != nil && s.parsed.stream.behaviorHints?.bingeGroup == last.bingeGroup && s.parsed.stream.addonName == last.addon
    }

    private func start(_ s: ScoredStream) {
        on = s; failed = nil
        // Read ahead as on a small Mac: iOS ends an app that takes much more.
        let options = StreamSetup.options(StreamOpening(url: s.link, headers: StreamSetup.headers(of: s.parsed.stream), highBitrate: StreamSetup.isHighBitrate(s.parsed)), memory: 4 << 30)
        player.load(s.link, start: play.startMs.map { Double($0) / 1000 }, options: options)
    }

    /// A source that didn't come up gives way to the next best; one that breaks later says so.
    private func nextSource(_ e: PlayerError?) {
        guard let was = on else { return }
        dead.insert(was.link)
        if up { save(resting: true) }
        if !up, dead.count < 5, let next = list.found.first(where: { !dead.contains($0.link) }) { return start(next) }
        failed = tr("Harbor couldn't play this source")
        controls = true
    }

    // MARK: Places

    private func save(resting: Bool) {
        guard up, let of = state.duration, of > 0 else { return }
        if resting, let on { model.remember(on, for: play) }
        model.keepPlace(play, offsetMs: Int(state.position * 1000), durationMs: Int(of * 1000), resting: resting)
    }

    /// Put away: iOS gives a moment to finish sending.
    private func saveAway() {
        save(resting: true)
        let turn = Turn(), saving = model.saving
        turn.begin()
        Task { await saving?.value; turn.end() }
    }

    private func close() {
        save(resting: true)
        player.pause()
        Orientation.film(false)
        dismiss()
    }

    // MARK: What lies over the film

    private var waiting: some View {
        ZStack {
            Picture(play.title.wide, or: play.title.backdrop, side: 900).ignoresSafeArea().opacity(0.35).blur(radius: 6)
            VStack(spacing: 22) {
                TitleMark(title: play.title, width: 280, height: 110)
                if let l = play.line { Text(l).font(.system(size: 15)).foregroundStyle(.white.opacity(0.7)) }
                if let failed { Text(failed).font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center) } else { ProgressView().controlSize(.large).tint(.white) }
            }
            .padding(40)
        }
    }

    /// One tap shows or hides the buttons; two at a side skip.
    private var taps: some View {
        HStack(spacing: 0) {
            ForEach([-10, 10], id: \.self) { by in
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { jump(by) }
                    .onTapGesture { controls.toggle(); touched = .now }
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }

    private func jump(_ by: Int) {
        player.seek(by: Double(by))
        let at = Date.now, more = skipped.map { $0.by.signum() == by.signum() ? $0.by : 0 } ?? 0
        withAnimation(Motion.quick) { skipped = (more + by, at) }
        Task { try? await Task.sleep(for: .milliseconds(700)); if skipped?.at == at { withAnimation(Motion.quick) { skipped = nil } } }
    }

    private func skip(_ by: Int) -> some View {
        Text(verbatim: by > 0 ? "+\(by)" : "\(by)").font(.system(size: 26, weight: .bold)).monospacedDigit().contentTransition(.numericText())
            .padding(.horizontal, 22).padding(.vertical, 12).background(.black.opacity(0.5), in: .capsule)
            .frame(maxWidth: .infinity, alignment: by > 0 ? .trailing : .leading).padding(.horizontal, 80).allowsHitTesting(false)
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                round("xmark", tr("Close"), 17, 44) { close() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(play.title.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    let line = [play.line, on?.quality].compactMap { $0 }.joined(separator: " · ")
                    if !line.isEmpty { Text(line).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                }
                Spacer(minLength: 8)
                // Kept up long enough to choose something in it.
                TrackMenu(player: player, subtitles: subtitles, sources: list.found, on: on?.link, add: add, change: change) { touched = .now + 12 }
            }
            Spacer()
            if up {
                HStack(spacing: 46) {
                    round("gobackward.10", tr("Seek back"), 24, 56) { player.seek(by: -10) }
                    round(state.paused ? "play.fill" : "pause.fill", tr(state.paused ? "Play" : "Pause"), 32, 74) { player.togglePause() }
                    round("goforward.10", tr("Seek forward"), 24, 56) { player.seek(by: 10) }
                }
            }
            Spacer()
            if up { FilmLine(player: player, held: $held) { touched = .now } }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background { LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .black.opacity(0.15), location: 0.35), .init(color: .black.opacity(0.15), location: 0.65), .init(color: .black.opacity(0.7), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false) }
    }

    private func round(_ symbol: String, _ words: String, _ size: CGFloat, _ side: CGFloat, _ go: @escaping () -> Void) -> some View {
        Button { touched = .now; go() } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: side, height: side).contentShape(Circle())
        }
        .buttonStyle(Pressed(scale: 0.88)).accessibilityLabel(words)
    }

    private func change(to s: ScoredStream) {
        if up { save(resting: true); play.startMs = Int(state.position * 1000) }
        start(s)
    }

    private func add(_ s: AddonSubtitle) {
        let before = Set(state.subtitleTracks.map(\.number))
        player.addSubtitle(s.url, title: s.addon, lang: s.lang)
        Task {
            // Shown once mpv has read it.
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(100))
                if let t = state.subtitleTracks.first(where: { !before.contains($0.number) }) { return player.select(.sub, number: t.number) }
            }
        }
    }

    fileprivate static func name(_ t: Track) -> String {
        let words = [t.lang.map(language), t.title].compactMap { $0 }.filter { !$0.isEmpty }
        return words.isEmpty ? "#\(t.number)" : words.joined(separator: " · ")
    }
    fileprivate static func language(_ code: String) -> String { Locale(identifier: Words.current.language).localizedString(forIdentifier: code)?.localizedCapitalized ?? code }

    static func clock(_ s: Double) -> String {
        let t = Int(s.rounded(.down)), h = t / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Where the film is, and moving it. By itself, so that its ticking draws nothing else anew: a menu
/// being pressed would lose the finger.
private struct FilmLine: View {
    let player: PhonePlayer
    @Binding var held: Double?
    let touch: () -> Void
    private var state: PlayerState { player.state }

    var body: some View {
        let of = state.duration ?? 0, at = held ?? state.position
        return HStack(spacing: 14) {
            Text(PlayerPage.clock(at)).frame(minWidth: 52, alignment: .leading)
            GeometryReader { g in
                let share = of > 0 ? min(1, max(0, at / of)) : 0, ahead = of > 0 ? min(1, (state.position + state.bufferedAhead) / of) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white.opacity(0.28)).frame(width: g.size.width * ahead)
                    Capsule().fill(.white).frame(width: max(5, g.size.width * share))
                }
                .frame(height: held == nil ? 5 : 11).frame(maxHeight: .infinity).contentShape(Rectangle())
                .animation(Motion.quick, value: held == nil)
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    guard of > 0 else { return }
                    held = min(of, max(0, v.location.x / g.size.width * of))
                }.onEnded { _ in
                    if let held { player.seek(to: held) }
                    touch()
                    // The line stays at the finger until the film is there.
                    Task { try? await Task.sleep(for: .milliseconds(350)); held = nil }
                })
            }
            .frame(height: 40)
            Text("-" + PlayerPage.clock(max(0, of - at))).frame(minWidth: 58, alignment: .trailing)
        }
        .font(.system(size: 14, weight: .medium)).monospacedDigit()
        .accessibilityElement().accessibilityLabel(tr("Position")).accessibilityValue(PlayerPage.clock(at))
        .accessibilityAdjustableAction { d in player.seek(by: d == .increment ? 10 : -10) }
    }
}

/// Subtitles, sound and the other sources.
private struct TrackMenu: View {
    let player: PhonePlayer
    let subtitles: [AddonSubtitle]
    let sources: [ScoredStream]
    let on: String?
    let add: (AddonSubtitle) -> Void
    let change: (ScoredStream) -> Void
    let opened: () -> Void
    private var state: PlayerState { player.state }

    var body: some View {
        Menu {
            Menu(tr("Subtitles")) {
                Button { player.select(.sub, number: nil) } label: { check(tr("Off"), !state.subtitleTracks.contains(where: \.selected)) }
                ForEach(state.subtitleTracks) { t in Button { player.select(.sub, number: t.number) } label: { check(PlayerPage.name(t), t.selected) } }
                let more = subtitles.filter { s in !state.subtitleTracks.contains { $0.externalFilename == s.url } }.prefix(40)
                if !more.isEmpty { Divider() }
                ForEach(Array(more), id: \.url) { s in Button("\(PlayerPage.language(s.lang)) · \(s.addon)") { add(s) } }
            }
            if state.audioTracks.count > 1 {
                Menu(tr("Audio")) { ForEach(state.audioTracks) { t in Button { player.select(.audio, number: t.number) } label: { check(PlayerPage.name(t), t.selected) } } }
            }
            if sources.count > 1 {
                Menu(tr("Sources")) {
                    ForEach(sources.prefix(20), id: \.link) { s in Button { change(s) } label: { check([s.quality, s.facts].joined(separator: "\n"), s.link == on) } }
                }
            }
        } label: {
            Image(systemName: "captions.bubble").font(.system(size: 19, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle())
        }
        .accessibilityLabel(tr("Subtitles")).simultaneousGesture(TapGesture().onEnded(opened))
    }

    @ViewBuilder private func check(_ words: String, _ on: Bool) -> some View { if on { Label(words, systemImage: "checkmark") } else { Text(words) } }
}
