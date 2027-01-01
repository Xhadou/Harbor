import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// The player over the whole window: the picture, and the controls over it (transport.tsx).
struct PlayerScreen: View {
    let app: AppModel
    @State private var model: PlayerModel
    @FocusState private var focused: Bool
    /// The loader opens into the film.
    @State private var opening = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The height of the picture while the player is small, over a page.
    let film: CGFloat?

    init(app: AppModel, request: PlaybackRequest, film: CGFloat? = nil) {
        self.app = app
        self.film = film
        _model = State(initialValue: PlayerModel(request: request, app: app))
    }

    private var state: PlayerState { model.state }

    var body: some View {
        let docked = app.sideDock.on
        VStack(spacing: 0) {
            if docked { DockHead(app: app, model: model).transition(.opacity) }
            stage(docked)
                .frame(height: film)
                .frame(maxHeight: film.map { app.sideDock.small ? 0 : $0 } ?? .infinity, alignment: .top)
                .clipped()
                .allowsHitTesting(!docked)
                .overlay { if docked, !app.sideDock.small { DockStatus(model: model).transition(.opacity) } }
            if docked { DockFoot(app: app, model: model).transition(.opacity) }
        }
        .environment(\.blackMenus, model.extras.blackMenus)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onContinuousHover { phase in if docked { return }; if case .active = phase { model.pointerMoved() } else { model.pointerLeft() } }
        #if HARBOR_DRIVE
        .onReceive(NotificationCenter.default.publisher(for: DevDrive.moved)) { _ in if !docked { model.activity() } }
        #endif
        .stageMouse(model, on: !docked)
        .panelMenu(when: { model.hasMenu && !docked }) { PictureClickMenu(app: app, model: model) }
        .focusable(!docked)
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = !docked
            model.start()
        }
        .onChange(of: docked) { _, small in if !small { focused = true; model.activity() } }
        // One thing is heard at a time.
        .onChange(of: app.trailer != nil) { _, on in if docked, on != model.state.paused { model.togglePause() } }
        .onChange(of: docked || model.controlsShown || model.end.on) { _, on in WindowButtons.show(on) }
        // A panel opened without the pointer (VoiceOver) brings the controls it stands on with it.
        .onChange(of: model.tools.panel) { _, open in if open != nil { model.activity() } }
        .onDisappear { WindowButtons.show(true) }
    }

    private func stage(_ docked: Bool) -> some View {
        ZStack {
            // Numbered: what leaves a stack is otherwise drawn behind all of it, and wouldn't be seen fading.
            Color.black.zIndex(-2)
            if model.end.on { EndBackdrop(model: model).transition(.opacity).zIndex(-1) }
            PlayerVideoView(player: model.player).modifier(FilmPlace(model: model))
            if !model.end.on { SecondLine(model: model).transition(.opacity) }
            CastCover(model: model)
            if !model.awaitingFrame, state.buffering || state.seeking {
                WaitingMark()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            if !docked { full.transition(.opacity) }
        }
        .animation(Motion.pick(.easeOut(duration: 0.32), reduce: reduceMotion), value: model.awaitingFrame)
        .animation(Motion.pick(.easeOut(duration: 0.32), reduce: reduceMotion), value: opening)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.failure)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.prompt)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: state.buffering || state.seeking)
    }

    /// What stands over the picture while it fills the window.
    private var full: some View {
        ZStack {
            controls
            CastBar(model: model)
            // Nothing stands on the film before the loader has opened.
            if !model.end.on { pills.opacity(opening ? 0 : 1).transition(.opacity) }
            if model.tools.editing { PanelGhosts(model: model).transition(.opacity) }
            if model.tools.editing { LayoutEditor(model: model).transition(.opacity.combined(with: .scale(scale: 0.96))) }
            if !model.kid { SyncLayer(sync: model.sync, aside: model.tools.bar != nil) { model.open(bar: .sync) } }
            PlayerOverlays(model: model).opacity(opening ? 0 : 1)
            // Its words are gone by the time the controls are there again.
            if model.end.on { EndScreen(model: model).transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(Motion.quick))) }
            cover
            StreamPillView(model: model)
            PlayerToast(model: model)
            if let live = model.live { LiveLayer(app: app, model: model, seat: live) }
            if let prompt = model.prompt { PlayerPromptView(model: model, prompt: prompt).transition(.opacity) }
            if let party = model.party { RoomLayer(model: model, party: party) }
        }
    }

    private var controls: some View {
        // Under the loader they would show through as the player fades away.
        let under = opening || model.live == nil && (model.awaitingFrame || model.failure != nil)
        let shown = model.controlsShown && !under && !model.tools.locked && !model.inLobby && model.live?.covers != true && !model.tools.drawing && !model.end.on
        return Group {
            if model.kid { KidsControls(model: model) } else { ControlsOverlay(model: model) }
        }
        .environment(\.barsShown, shown)
        .overlayPreferenceValue(ControlPlaces.self) { PanelHost(model: model, places: $0) }
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .animation(shown ? Motion.quick : .easeOut(duration: 0.4), value: shown)
    }

    // MARK: What stands before the film or in its place

    @ViewBuilder private var cover: some View {
        if let swarm = model.swarm, !model.awaitingFrame, !opening, model.controlsShown, app.playerExtras.peerChip {
            SwarmChip(swarm: swarm)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 28).padding(.top, 64)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
        LoaderCover(model: model, opening: $opening)
        if let failure = model.failure, !model.request.isRemote, !model.request.isLive, !model.request.fromPlaylist {
            FileErrorPage(path: model.request.file?.path ?? model.request.url, said: failure.said, back: { model.close() }, retry: { model.retry() })
                .transition(.opacity)
        } else if let failure = model.failure, failure.exhausted, model.request.hasOthers {
            ExhaustedPage(title: model.request.title, art: model.request.episode?.thumbnail ?? model.request.title.backdrop,
                          episode: model.request.numbers.map { " " + tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? "",
                          tried: model.tried, last: failure.host, kid: model.kid, browse: { model.chooseSource() }, back: { model.close() })
                .transition(.opacity)
        } else if let failure = model.failure {
            ZStack {
                FilmBackdrop(request: model.request).contentShape(Rectangle()).onTapGesture {}
                if failure.down { DebridDownCard(retry: { model.retry() }, back: { model.chooseSource() }) } else {
                SourceErrorCard(error: failure, retry: { model.retry() }, choose: !model.request.hasOthers ? nil : { model.chooseSource() })
                }
            }
            .overlay(alignment: .topLeading) { BackButton(action: { model.close() }) }
            .transition(.opacity)
        }
    }

    // MARK: Skip pill and Up Next

    private var pills: some View {
        VStack(alignment: .trailing, spacing: 12) {
            Spacer()
            if let s = model.activeSkip { SkipPill(model: model, segment: s).transition(.opacity.combined(with: .offset(x: 16))) }
            if model.undo != nil {
                Button { model.undoSkip() } label: {
                    Label(tr("Undo skip"), systemImage: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16).frame(height: 36).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.opacity.combined(with: .offset(x: 16)))
            }
            if let left = model.upNextLeftMs, let next = model.upcoming {
                UpNextCard(title: next.title, video: next.video, leftMs: left, countdownMs: model.plan?.countdownMs, mask: next.video == nil ? .init() : app.mask(watched: false, next: true),
                           play: model.playNext, cancel: model.dismissUpNext)
                    .transition(.opacity.combined(with: .offset(x: 24)))
            }
        }
        .padding(.trailing, 28)
        .padding(.bottom, model.controlsShown ? max(150, model.bars.right + 14) : 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.activeSkip)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.undo)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.upNextLeftMs == nil)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.controlsShown)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.bars)
    }

}

/// The close, minimise and zoom buttons, which fade with the player's controls.
@MainActor
enum WindowButtons {
    static func show(_ on: Bool) {
        guard let window = NSApp.windows.first(where: { $0.title == "Loaf" }) else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = on ? 0.2 : 0.4
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(kind)?.animator().alphaValue = on ? 1 : 0
            }
        }
        if !on { PlayerModel.hidePointer() }
    }
}

/// "Up next in 12s": the next episode, Play now, and a way to stay (skip-pill.tsx UpNextCard).
struct UpNextCard: View {
    let title: TitleRef
    let video: Video?
    let leftMs: Int
    let countdownMs: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedFill: CGFloat?
    /// What the profile hides of an episode it hasn't seen: the name goes, as a frosted one would still be read.
    var mask = AppModel.Mask()
    let play: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RemoteImage(video?.thumbnail ?? title.backdrop, width: 148, height: 92)
                .frame(width: 148, height: 92)
                .hidden(mask.still, radius: 14)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(leftMs > 0 && countdownMs != nil ? tr("Up next in {s}s", ["s": Int((Double(leftMs) / 1000).rounded(.up))]) : tr("Up Next"))
                    .font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Text(video.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + (mask.title ? "" : " · \($0.label)") } ?? title.name)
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
                let fill = min(1, max(0, 1 - CGFloat(leftMs) / CGFloat(total)))
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.85))
                        .frame(width: g.size.width * (animatedFill ?? fill), height: 3.5)
                }
                .onChange(of: leftMs, initial: true) { previous, current in
                    // Bridge the player's quarter-second samples. Snap on seeks and resets.
                    let step = previous - current
                    let smooth = !reduceMotion && step > 0 && step <= 1000
                    withAnimation(smooth ? .linear(duration: 0.25) : nil) { animatedFill = fill }
                }
                .frame(height: 3.5)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

