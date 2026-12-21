import HarborKit
import SwiftUI

/// The window's content: whichever screen the account is at, and the player over all of it.
public struct RootView: View {
    let model: AppModel
    @State private var width: CGFloat = 1280
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            screen
                .id("\(screenKey)-\(model.language)")
                .transition(screenTransition)
            if let request = model.playback {
                PlayerScreen(app: model, request: request)
                    .id(request.id)
                    .zIndex(10)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .environment(\.windowWidth, width)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .environment(\.layoutDirection, model.language == "ar" ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: model.language))
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .frame(minWidth: 960, minHeight: 600)
    }

    @ViewBuilder private var screen: some View {
        switch model.phase {
        case .signIn: SignInView(model: model)
        case .recovery(let code): RecoveryView(model: model, code: code)
        case .who: WhoView(model: model)
        case .pin(let p): PinView(model: model, profile: p)
        case .main: MainView(model: model)
        }
    }

    private var screenKey: String {
        switch model.phase {
        case .signIn: "signIn"
        case .recovery: "recovery"
        case .who: "who"
        case .pin(let p): "pin-\(p.syncId)"
        case .main: "main-\(model.active?.syncId ?? "")"
        }
    }

    /// Going in, the new screen settles from a little larger while the old one recedes; going back
    /// is the same movement the other way round.
    private var screenTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let forward = model.forward
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: forward ? 1.04 : 0.96)),
            removal: .opacity.combined(with: .scale(scale: forward ? 0.96 : 1.04)))
    }
}
