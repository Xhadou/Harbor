import HarborKit
import SwiftUI

/// What the steps of an account's pages stand on: the step, the way back over it, and what stays at the foot.
///
/// The step stands in the middle of the window, and with a keyboard up in the middle of what that leaves. The foot's first
/// line rides on the keyboard.
struct StepFrame<Step: View, Foot: View>: View {
    let page: GatePage
    let depth: Int
    @Binding var typing: GatePage?
    /// Nil where there is nowhere to go back to.
    let back: (() -> Void)?
    /// Nothing on the step itself leads back: there is an arrow for it. The finger from the edge always does.
    var arrow = false
    @ViewBuilder let step: (GatePage) -> Step
    /// Told how far the keyboard is up.
    @ViewBuilder let foot: (CGFloat) -> Foot
    /// The page with the keyboard away: its height, and how much lower than the window's its middle is.
    @State private var whole = Whole()
    /// The tallest its keyboard was.
    @State private var tall: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { room in
            let whole = max(whole.height, room.size.height)
            let keys = whole - room.size.height, tall = max(tall, keys)
            // How far the keyboard is up. The row of passwords over it comes and goes between two steps: everything stays as it was with that.
            let up = min(1, keys / max(1, tall - 60)), floor = whole - tall * up
            // As much is kept free above the step as below it.
            let foot: CGFloat = Foot.self == EmptyView.self ? 0 : 68 - 46 * up, kept = max(44, foot)
            ScrollView {
                VStack(spacing: 0) {
                    StepStage(page: page, depth: depth, step: step)
                        .frame(minHeight: max(0, floor - kept * 2)).offset(y: -self.whole.off * (1 - up)).padding(.top, kept)
                    VStack(spacing: 0) { self.foot(up) }.frame(height: foot, alignment: .top).padding(.top, kept - foot)
                }
                .frame(maxWidth: 420).padding(.horizontal, 26).frame(maxWidth: .infinity)
                .contentShape(.rect).onTapGesture { typing = nil }
                .overlay(alignment: .topLeading) { arrowBack.padding(.leading, 14) }
            }
            // Pulled down, the keyboard goes with the finger.
            .onChange(of: keys) { _, now in if now > 200 { self.tall = max(tall, now) } }
            .scrollBounceBehavior(up > 0 ? .always : .basedOnSize).scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
        }
        .background {
            Color.clear.onGeometryChange(for: Whole.self) { Whole(height: $0.size.height, off: ($0.safeAreaInsets.top - $0.safeAreaInsets.bottom) / 2) } action: { whole = $0; tall = 0 }
                .ignoresSafeArea(.keyboard)
        }
        .gesture(EdgeBack(right: direction == .rightToLeft, go: back))
        .onChange(of: page) { _, now in
            typing = now.types ? now : nil
            // Where nothing takes the keyboard, VoiceOver begins with what is new.
            if !now.types { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        }
    }

    private var arrowBack: some View {
        let on = arrow && back != nil
        return Button { back?() } label: { Image(systemName: "arrow.backward").font(.title3.weight(.medium)).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(StepLinkStyle(low: true))
            .opacity(on ? 1 : 0).disabled(!on).accessibilityHidden(!on).animation(.easeOut(duration: 0.3), value: on)
            .accessibilityLabel(tr("Back"))
    }
}

private struct Whole: Equatable { var height: CGFloat = 0, off: CGFloat = 0 }

extension GatePage {
    /// There is something to type on it.
    var types: Bool {
        switch self {
        case .ask(let place): place.ask != .agree
        case .key(let at): at == .typing
        case .checking, .code: false
        }
    }
}

struct HarborMark: View {
    var size: CGFloat = 76
    var body: some View {
        if let icon = UIImage(named: "Mark") { Image(uiImage: icon).resizable().frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.224, style: .continuous)).accessibilityHidden(true) }
    }
}

/// Drawn in from the edge the pages come from: a step back, as everywhere on a phone.
private struct EdgeBack: UIGestureRecognizerRepresentable {
    let right: Bool
    let go: (() -> Void)?

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var went = false
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let g = UIScreenEdgePanGestureRecognizer()
        g.delegate = context.coordinator
        updateUIGestureRecognizer(g, context: context)
        return g
    }

    func updateUIGestureRecognizer(_ g: UIScreenEdgePanGestureRecognizer, context: Context) {
        g.edges = right ? .right : .left
        g.isEnabled = go != nil
    }

    func handleUIGestureRecognizerAction(_ g: UIScreenEdgePanGestureRecognizer, context: Context) {
        if g.state == .began { context.coordinator.went = false }
        guard g.state == .changed || g.state == .ended, !context.coordinator.went, abs(g.translation(in: g.view).x) > 40 else { return }
        context.coordinator.went = true
        go?()
    }
}
