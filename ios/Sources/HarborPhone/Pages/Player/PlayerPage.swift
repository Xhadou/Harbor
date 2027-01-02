import HarborKit
import HarborPlayer
import SwiftUI

/// The film over the whole screen, lying down. The app goes black, turns unseen, and the film comes up out of it;
/// the same way back.
struct PlayerPage: View {
    let request: PlaybackRequest
    /// The film is over or in its window: the page goes.
    let leaves: Bool
    let gone: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: PlayerModel?
    @State private var black = false
    @State private var lies = false
    private let keeper = FilmKeeper.shared

    var body: some View {
        ZStack {
            Color.black.opacity(black ? 1 : 0)
            if let model { PlayerStage(model: model, app: app).id(ObjectIdentifier(model)).opacity(keeper.filmSeen ? 1 : 0) }
        }
        .ignoresSafeArea()
        .statusBarHidden(black)
        .persistentSystemOverlays(.hidden)
        .presentationBackground(.clear)
        // A timeline runs left to right in every language; the words in the panels turn back.
        .environment(\.layoutDirection, .leftToRight)
        .onGeometryChange(for: Bool.self, of: { $0.size.width > $0.size.height }) { lies = $0 }
        .onChange(of: request.id, initial: true) {
            keeper.pageUp = true
            model = keeper.film(request, app)
            model?.showSecondByPlayer()
        }
        .task(id: [leaves ? nil : request.id]) { leaves ? await go() : await come() }
    }

    private func come() async {
        await fade(0.28) { black = true }
        await turned(true)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.4)) { keeper.filmSeen = true }
    }

    private func go() async {
        guard await Self.through({ await fade(0.28) { keeper.filmSeen = false } }, { await turned(false) }, { await fade(0.32) { black = false } }) else {
            // The page itself was taken away, not the film asked back: nobody else turns the phone.
            if !app.playerCovers { keeper.turn(sideways: false); keeper.pageUp = false }
            return
        }
        keeper.pageUp = false
        gone()
    }

    /// One step after another. Called off, as when the film is asked back, it does none of those left: false.
    static func through(_ steps: @MainActor () async -> Void...) async -> Bool {
        for step in steps where !Task.isCancelled { await step() }
        return !Task.isCancelled
    }

    /// Till it is seen, not only asked for: a turn under half a black shows.
    private func fade(_ seconds: Double, _ change: @escaping () -> Void) async {
        await withCheckedContinuation { done in withAnimation(.easeOut(duration: seconds), completionCriteria: .removed, change) { done.resume() } }
    }

    /// Till the screen has turned: at once where it already lies so, and never longer than a turn takes.
    private func turned(_ sideways: Bool) async {
        keeper.turn(sideways: sideways)
        guard lies != sideways, UIDevice.current.userInterfaceIdiom == .phone else { return }
        for _ in 0..<45 where lies != sideways { try? await Task.sleep(for: .milliseconds(20)) }
        // The page has its new size as the turn begins.
        try? await Task.sleep(for: .milliseconds(320))
    }
}

/// Counts the lines of what is said while the controls need to know. A view of its own: the stage isn't drawn again for each cue.
private struct CueMeter: View {
    let model: PlayerModel, room: CGSize, on: Bool
    @Binding var lines: Int
    @State private var last: BarsRoom.Said?

    var body: some View {
        Color.clear.onChange(of: on ? BarsRoom.Cue(model, room) : nil, initial: true) { _, cue in
            let said = cue?.said
            if let said, case let now = said.kept(lines, since: last), now != lines { lines = now }
            last = said
        }
    }
}

/// The picture and what stands over it.
struct PlayerStage: View {
    let model: PlayerModel
    let app: AppModel
    @State private var taps = TapSkips()
    @State private var waiting: Task<Void, Never>?
    @State private var skipped: Skipped?
    @State private var drawn: CGFloat = 0
    @State private var pressed = false
    /// Skip Intro and Up Next, as large as they are over the foot of the controls.
    @State private var pills = CGSize.zero
    @State private var room = CGSize.zero
    @State private var foot = BarsFoot()
    /// How much smaller the subtitles are while no panel is open.
    @State private var usual = 1.0
    /// How many lines of subtitles are made room for (`BarsRoom.Said`).
    @State private var lines = 2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Skipped: Equatable { var forward: Bool, seconds: Int, turn: Int }

    private var quick: Animation { Motion.pick(Motion.quick, reduce: reduceMotion) }
    private var covered: Bool { model.awaitingFrame || model.failure != nil }

    var body: some View {
        let bars = model.controlsShown && !covered && !model.end.on && model.prompt == nil
        let stands = BarsRoom(model, room, lines: lines, foot: foot.height(beside: model.panel != nil), pills: pills, volume: !app.isKidOn).keeping(model.panel == nil ? 0 : usual)
        ZStack {
            PhoneVideo(model.player)
                .scaleEffect(1 - min(drawn, 300) / 1400).offset(y: drawn * 0.55)
                .accessibilityHidden(true)
            LinesBeside(model: model, room: room, shrink: bars ? stands.shrink : 1)
            FilmTouches(tapped: tap, held: hold, pinched: pinch, drawn: { drawn = $0 }, letGo: letGo)
                .accessibilityElement().accessibilityLabel(model.request.title.name).accessibilityHint(model.controlsShown ? tr("Hide controls") : tr("Show controls"))
                .accessibilityAddTraits(.isButton).accessibilityAction { toggleBars() }
            if !covered, model.state.buffering || model.state.seeking, !bars { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false).transition(.opacity) }
            if let skipped { SkipSign(skipped: skipped).transition(.opacity) }
            // Not only unseen: VoiceOver would find them, and iOS would show no volume of its own.
            ZStack { if bars, drawn == 0 { PlayerBars(model: model, app: app, stands: stands, beside: pills.width, foot: $foot, upright: room.height > room.width).transition(.opacity) } }
                .animation(Motion.pick(bars ? Motion.quick : .easeOut(duration: 0.35), reduce: reduceMotion), value: bars && drawn == 0)
            PlayerPills(model: model, app: app, over: bars ? foot : nil, inRow: bars && stands.inRow, size: $pills).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            if model.tools.held != nil { FastSign(model: model).transition(.opacity) }
            PlayerCover(model: model, app: app)
            PlayerPanel(model: model, app: app)
            if model.end.on { PlayerEnd(model: model, app: app).transition(.opacity) }
            if let p = model.prompt { PlayerAsk(model: model, prompt: p).transition(.opacity) }
            PlayerWords(model: model)
            NextAskWatch(model: model)
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { room = $0 }
        .modifier(RateKeeper(model: model))
        .onChange(of: bars ? stands.cover : 0) { model.coverShare = $1 }
        .onChange(of: bars ? stands.shrink : 1, initial: true) { model.subtitleShrink = $1; if model.panel == nil { usual = $1 } }
        .background { CueMeter(model: model, room: room, on: bars, lines: $lines) }
        .onChange(of: bars && drawn == 0, initial: true) { model.input.bars(up: $1, model) }
        .foregroundStyle(Theme.ink)
        .animation(quick, value: covered)
        .animation(quick, value: model.failure)
        .animation(quick, value: model.prompt)
        .animation(quick, value: model.panel)
        .animation(quick, value: skipped)
        .animation(quick, value: model.state.buffering || model.state.seeking)
    }

    // MARK: Fingers

    private func toggleBars() {
        withAnimation(quick) { if model.controlsShown { model.controlsShown = false } else { model.activity() } }
    }

    private func tap(_ at: CGPoint, _ width: CGFloat) {
        guard !covered, model.prompt == nil else { return }
        if model.panel != nil { return model.closePanels() }
        if model.input.tapIsMenus { return model.activity() }
        waiting?.cancel()
        switch taps.tap(TapSkips.side(at.x, of: width), at: ProcessInfo.processInfo.systemUptime) {
        case .waits:
            waiting = Task {
                try? await Task.sleep(for: .seconds(TapSkips.pair))
                if !Task.isCancelled { toggleBars() }
            }
        case .skips(let side, let total):
            let forward = side == .forward, step = forward ? model.seekForward : model.seekBack
            model.go(by: forward ? step : -step)
            Touch.light()
            let now = Skipped(forward: forward, seconds: Int(step) * total, turn: total)
            skipped = now
            waiting = Task {
                try? await Task.sleep(for: .seconds(TapSkips.row))
                if !Task.isCancelled, skipped == now { skipped = nil }
            }
        }
    }

    private func hold(_ on: Bool) {
        guard on != pressed, !covered, model.panel == nil else { return }
        if on { pressed = model.hold(true); if pressed { Touch.light() } } else { pressed = false; model.hold(false) }
    }

    private func pinch(_ out: Bool) {
        guard !covered, model.panel == nil else { return }
        model.fill(out)
    }

    private func letGo(_ closes: Bool) {
        if closes { return model.askToLeave() }
        withAnimation(Motion.pick(.snappy(duration: 0.3), reduce: reduceMotion)) { drawn = 0 }
    }
}

/// What a finger feels: a light tap for what was added, marked or skipped.
@MainActor
enum Touch {
    private static let tap = UIImpactFeedbackGenerator(style: .light)
    static func light() { tap.impactOccurred() }
}

extension PlayerModel {
    /// The one panel that is open.
    enum Panel: Hashable { case subtitles, audio, episodes, sources }
    var panel: Panel? {
        if tools.episodes { return .episodes }
        return switch tools.panel { case .subtitles: .subtitles; case .audio: .audio; case .sources: .sources; default: nil }
    }

    func open(_ p: Panel) {
        activity()
        tools.set {
            tools.closePanel(); tools.episodes = p == .episodes
            switch p {
            case .subtitles: tools.toggle(.subtitles, from: .subtitles)
            case .audio: tools.toggle(.audio, from: .audio)
            case .sources: tools.toggle(.sources, from: .sources)
            case .episodes: break
            }
        }
    }

    func closePanels() { tools.set { tools.closePanel(); tools.episodes = false }; activity() }

    var fills: Bool { picture.fill.mode.id == "fill" }
    func fill(_ on: Bool) {
        guard on != fills else { return }
        picture.pickFill(on ? "fill" : "fit")
        Touch.light()
    }
}
