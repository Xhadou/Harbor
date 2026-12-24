import HarborKit
import HarborPlayer
import SwiftUI

/// The film over the whole screen, lying down.
struct PlayerPage: View {
    let request: PlaybackRequest
    @Environment(AppModel.self) private var app
    @State private var model: PlayerModel?

    var body: some View {
        ZStack {
            Color.black
            if let model { PlayerStage(model: model, app: app).transition(.opacity) }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .presentationBackground(.black)
        // A timeline runs left to right in every language; the words in the panels turn back.
        .environment(\.layoutDirection, .leftToRight)
        .onAppear {
            FilmKeeper.shared.turn(sideways: true)
            model = FilmKeeper.shared.film(request, app)
            model?.showSecondByPlayer()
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Skipped: Equatable { var forward: Bool, seconds: Int, turn: Int }

    private var quick: Animation { Motion.pick(Motion.quick, reduce: reduceMotion) }
    private var covered: Bool { model.awaitingFrame || model.failure != nil }

    var body: some View {
        let bars = model.controlsShown && !covered && !model.end.on && model.panel == nil && model.prompt == nil
        ZStack {
            PhoneVideo(model.player)
                .scaleEffect(1 - min(drawn, 300) / 1400).offset(y: drawn * 0.55)
                .accessibilityHidden(true)
            FilmTouches(tapped: tap, held: hold, pinched: pinch, drawn: { drawn = $0 }, letGo: letGo)
                .accessibilityElement().accessibilityLabel(model.request.title.name).accessibilityHint(model.controlsShown ? tr("Hide controls") : tr("Show controls"))
                .accessibilityAddTraits(.isButton).accessibilityAction { toggleBars() }
            if !covered, model.state.buffering || model.state.seeking, !bars { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false).transition(.opacity) }
            if let skipped { SkipSign(skipped: skipped).transition(.opacity) }
            ZStack { PlayerBars(model: model, app: app) }
                .opacity(bars && drawn == 0 ? 1 : 0).allowsHitTesting(bars && drawn == 0).accessibilityElement(children: .contain).accessibilityHidden(!bars)
                .animation(Motion.pick(bars ? Motion.quick : .easeOut(duration: 0.35), reduce: reduceMotion), value: bars && drawn == 0)
            PlayerPills(model: model, app: app, raised: bars)
            if model.tools.held != nil { FastSign(model: model).transition(.opacity) }
            PlayerCover(model: model, app: app)
            PlayerPanel(model: model, app: app)
            if model.end.on { PlayerEnd(model: model, app: app).transition(.opacity) }
            if let p = model.prompt { PlayerAsk(model: model, prompt: p).transition(.opacity) }
            PlayerWords(model: model)
            NextAskWatch(model: model)
        }
        .modifier(RateKeeper(model: model))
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
