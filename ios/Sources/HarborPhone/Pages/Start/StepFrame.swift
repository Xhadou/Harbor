import HarborKit
import SwiftUI

/// What the steps of an account's pages stand on: Harbor's mark, the way back beside it, the step, and what stays at the foot.
///
/// It is laid out from the top, as if the keyboard were always up, so that nothing moves when that comes or goes. Only the
/// foot does: its first line rides on the keyboard.
struct StepFrame<Step: View, Foot: View>: View {
    let page: GatePage
    let depth: Int
    @Binding var typing: GatePage?
    /// Nil where there is nowhere to go back to.
    let back: (() -> Void)?
    @ViewBuilder let step: (GatePage) -> Step
    /// Told how far the keyboard is up.
    @ViewBuilder let foot: (CGFloat) -> Foot
    /// The page's height with the keyboard away.
    @State private var whole: CGFloat = 0
    /// The tallest its keyboard was.
    @State private var tall: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { room in
            let whole = max(whole, room.size.height), look = Look(whole)
            let keys = whole - room.size.height, tall = max(tall, keys)
            // How far the keyboard is up. The row of passwords over it comes and goes between two steps: the foot stays above where that was.
            let up = min(1, keys / max(1, tall - 60)), floor = whole - tall * up, foot = Foot.self == EmptyView.self ? 0 : 68 - 46 * up
            ScrollView {
                VStack(spacing: 0) {
                    HarborMark(size: look.mark).frame(maxWidth: .infinity).overlay(alignment: .leading) { arrow }.padding(.top, look.top).padding(.bottom, look.gap)
                    StepStage(page: page, depth: depth, step: step)
                        .frame(minHeight: max(0, floor - look.top - look.mark - look.gap - foot), alignment: .top)
                    VStack(spacing: 0) { self.foot(up) }.frame(height: foot, alignment: .top)
                }
                .frame(maxWidth: 420).padding(.horizontal, 26).frame(maxWidth: .infinity)
                .contentShape(.rect).onTapGesture { typing = nil }
            }
            // Pulled down, the keyboard goes with the finger.
            .onChange(of: keys) { _, now in if now > 200 { self.tall = max(tall, now) } }
            .scrollBounceBehavior(up > 0 ? .always : .basedOnSize).scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
        }
        .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0; tall = 0 }.ignoresSafeArea(.keyboard) }
        .gesture(EdgeBack(right: direction == .rightToLeft, go: back))
        .onChange(of: page) { _, now in
            typing = now.types ? now : nil
            // Where nothing takes the keyboard, VoiceOver begins with what is new.
            if !now.types { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        }
    }

    /// Where things stand on a page this high.
    private struct Look {
        let mark: CGFloat, top: CGFloat, gap: CGFloat

        init(_ height: CGFloat) {
            let low = height < 700
            mark = low ? 48 : 60
            gap = low ? 14 : 22
            // In the middle of what a keyboard leaves.
            top = low ? 12 : min(150, max(20, (height - 700) / 2))
        }
    }

    private var arrow: some View {
        Button { back?() } label: { Image(systemName: "arrow.backward").font(.title3.weight(.medium)).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(StepLinkStyle(low: true)).padding(.leading, -12)
            .opacity(back == nil ? 0 : 1).disabled(back == nil).accessibilityHidden(back == nil).animation(.easeOut(duration: 0.3), value: back == nil)
            .accessibilityLabel(tr("Back"))
    }
}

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
