import HarborKit
import SwiftUI

/// The window's content, in a room that can be drawn larger or smaller.
public struct RootView: View {
    let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        ScaledPages(pages: RootPages(model: model))
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
            .frame(minWidth: 640, minHeight: 480)
    }
}

/// Whichever screen the account is at, and the player over all of it.
private struct RootPages: View {
    let model: AppModel
    @State private var width: CGFloat = 1280
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea().background(WindowFit())
            // Built still and unseen first, then shown: building it takes longer than a frame, and
            // would otherwise come out of the movement. It only fades, both ways: scaled, every card's
            // place in the window would change on each frame and all of it be laid out again.
            if model.phase == .main || model.settingUp {
                let shown = model.phase == .main
                MainView(model: model)
                    .opacity(shown ? 1 : 0.01)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown || model.covered || model.extras.greetings.isUp)
                    .id("main-\(model.active?.syncId ?? "")-\(model.language == "ar")")
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            if model.phase != .main {
                screen
                    .id("\(screenKey)-\(model.language)")
                    .transition(screenTransition)
            }
            if let request = model.playback {
                let away = model.playingAside && !model.sideDock.on
                PlayerPlace(dock: model.sideDock) { PlayerScreen(app: model, request: request, film: $0) }
                    .opacity(away ? 0 : 1)
                    .allowsHitTesting(!away)
                    .accessibilityHidden(away)
                    .id(request.id)
                    .zIndex(10)
                    // One picture into the other, both ways; scaled, the film would jump as its layer goes.
                    .transition(model.sideDock.on && !reduceMotion ? .opacity.combined(with: .offset(y: 28)) : .opacity)
            }
            if let r = model.choosingSubtitles {
                SubtitleStep(app: model, request: r)
                    .id(r.id)
                    .zIndex(9)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
            }
            if let stage = model.extras.layoutStage, model.phase == .main, model.playback == nil {
                LayoutStage(app: model)
                    .id(stage.id)
                    .zIndex(9)
                    .transition(reduceMotion ? .opacity : .grows(from: stage.origin))
            }
            if let trailer = model.trailer {
                TrailerScreen(model: model, request: trailer)
                    .zIndex(11)
                    .transition(reduceMotion ? .opacity : .grows(from: trailer.origin))
            }
        }
        .overlay { if model.phase == .main { PartyNotes(app: model, party: model.extras.party) } }
        .overlay {
            ZStack {
                if let q = model.peerQuestion {
                    PeerQuestionView(model: model, question: q).transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.03)))
                }
            }
        }
        .overlay { if model.phase == .main { Greetings(model: model, desk: model.extras.greetings) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.askWhoAgain() }
        .overlay(alignment: .top) { OfflineBar(model: model).id(model.language) }
        .overlay { SyncBadge(model: model).id(model.language) }
        .modifier(ComesBack(model: model))
        .overlay(alignment: .bottomTrailing) { UpdateSpot(quiet: model.playback != nil).id(model.language) }
        .modifier(CurfewGuard(model: model))
        .modifier(DoorsSettle(app: model))
        .disabled(model.adding != nil || model.viewing != nil || model.picturing != nil && model.phase == .main)
        .modifier(OverApp(model: model))
        .modifier(AppKeys(model: model))
        .modifier(MouseButtons(model: model))
        .panelHost(closesOn: [model.place.rawValue, model.pages.last?.id.description, model.playback?.id.description, model.searching ? "search" : nil, model.trailer == nil ? nil : "trailer", model.center.isOpen ? "settings" : nil, model.desk.dialog?.id.description])
        .overlay { if let c = TroubleDesk.shared.crash { CrashPage(model: model, crash: c).id(model.language).transition(.opacity) } }
        .overlay { if model.turning { Theme.canvas.ignoresSafeArea().transition(.opacity) } }
        .overlay { EntryStage().ignoresSafeArea() }
        .environment(\.windowWidth, width)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .environment(\.layoutDirection, model.language == "ar" ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: model.language))
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    @ViewBuilder private var screen: some View {
        switch model.phase {
        case .signIn: if let desk = model.gate { SignInView(model: model, desk: desk) }
        case .who, .pin: WhoView(model: model)
        case .main: EmptyView()
        }
    }

    private var screenKey: String {
        switch model.phase {
        case .signIn: "signIn"
        case .who, .pin: "who"
        case .main: "main"
        }
    }

    /// Going in, the new screen settles from a little larger while the old one recedes; going back
    /// is the same movement the other way round.
    private var screenTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let forward = model.forward
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: forward ? 1.04 : 0.96)),
            removal: leaving)
    }

    private var leaving: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: model.forward ? 0.96 : 1.04))
    }
}
