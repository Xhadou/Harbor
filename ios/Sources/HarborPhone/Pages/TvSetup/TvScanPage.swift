import HarborKit
import SwiftUI

/// The camera over the whole screen, looking for the code on a TV.
struct TvScanPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var desk = TvDesk.shared
    @State private var camera = CodeCamera()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch camera.state {
            case .refused: refused.transition(.opacity)
            case .asks, .runs: looks.transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) { RoundButton("xmark", tr("Close"), go: desk.close).padding(.horizontal, Theme.inset).padding(.top, 8) }
        .animation(Motion.open, value: camera.state)
        .task { await camera.open { [desk, app] in desk.saw($0, app) } }
        .onChange(of: desk.step == nil && phase == .active) { _, on in camera.run(on) }
        .onDisappear { camera.run(false) }
        .sensoryFeedback(.impact(weight: .medium), trigger: desk.taken) { $1 != nil }
        .foregroundStyle(Theme.ink).tint(Theme.ink)
    }

    // MARK: The code's place

    private var looks: some View {
        GeometryReader { g in
            let side = min(g.size.width - 96, g.size.height * 0.42, 300), top = max(74, g.size.height * 0.4 - side / 2)
            let place = CGRect(x: (g.size.width - side) / 2, y: top, width: side, height: side), found = desk.taken != nil
            ZStack(alignment: .top) {
                if camera.state == .runs { CameraPicture(session: camera.eye.session).ignoresSafeArea().accessibilityHidden(true).transition(.opacity) }
                Around(place: place).fill(.black.opacity(0.55), style: FillStyle(eoFill: true)).accessibilityHidden(true)
                RoundedRectangle(cornerRadius: Around.corner, style: .continuous).stroke(.white.opacity(found ? 0.4 : 0.9), lineWidth: 3)
                    .overlay { if found { ProgressView().controlSize(.large).tint(.white).padding(22).background(.black.opacity(0.55), in: .circle).transition(.opacity.combined(with: .scale(scale: 0.8))) } }
                    .frame(width: side, height: side).scaleEffect(found ? 0.94 : 1).padding(.top, top).accessibilityHidden(!found)
                words.frame(maxWidth: 420).frame(width: g.size.width, height: max(0, g.size.height - top - side), alignment: .top).padding(.top, top + side)
            }
        }
    }

    private var words: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(tr("Point the camera at the code on your TV.")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                ZStack(alignment: .top) {
                    Text(tr("Open Harbor on your TV, then scan the code it shows.")).foregroundStyle(.white.opacity(0.8)).opacity(desk.note == nil ? 1 : 0).accessibilityHidden(desk.note != nil)
                    if let note = desk.note { Text(note).fontWeight(.semibold).id(note).transition(.opacity) }
                }
                .font(.subheadline)
            }
            .multilineTextAlignment(.center).shadow(color: .black.opacity(0.5), radius: 8).padding(.horizontal, 32).padding(.vertical, 28).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
    }

    /// Everything but the code's place, out beyond the safe area's edges too.
    private struct Around: Shape {
        static let corner: CGFloat = 34
        let place: CGRect
        /// The place is where it is on the screen, whichever way the language is written.
        var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }
        func path(in rect: CGRect) -> Path {
            var p = Path(CGRect(x: -400, y: -400, width: rect.width + 800, height: rect.height + 800))
            p.addPath(Path(roundedRect: place, cornerRadius: Self.corner, style: .continuous))
            return p
        }
    }

    // MARK: Without it

    private var refused: some View {
        PadPage {
            VStack(spacing: 28) {
                GateHead(symbol: "camera", title: tr("Set up a TV"), text: tr("Harbor needs the camera to scan the code on your TV."))
                MainButton(tr("Open Settings")) { if let page = URL(string: UIApplication.openSettingsURLString) { System.open(page) } }
            }
        }
    }
}
