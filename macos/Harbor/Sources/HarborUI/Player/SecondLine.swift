import HarborKit
import HarborPlayer
import SwiftUI

/// The second subtitle. mpv's size for the main one (`sub-scale`) doesn't reach it: there it is always 32, so it is drawn here at the viewer's own.
struct SecondLine: View {
    let model: PlayerModel
    @State private var size = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.state, on = state.subtitleTracks.contains(where: \.second), look = model.subtitleLook, one = size.height / 720
        let lifted = model.controlsShown && look.liftsAboveControls
        Color.clear
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0; model.placeSubtitles() }
            .overlay(alignment: .top) {
                if on, model.secondOnTop, !state.secondText.isEmpty {
                    line(state.secondText, look, one).padding(.top, max(look.marginY * one, lifted ? 84 : 0) + 10 * one)
                }
            }
            .overlay(alignment: .bottom) {
                if on, !model.secondOnTop, !state.secondText.isEmpty {
                    // Over the main line, which may be two, and stands clear of the controls.
                    line(state.secondText, look, one).padding(.bottom, model.mainLineFoot * size.height + (Double(state.subtitleLines) * look.size * 1.06 + 6) * one)
                }
            }
            .animation(Motion.pick(.easeOut(duration: 0.26), reduce: reduceMotion), value: lifted)
            .environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false)
            // The small window has only mpv's picture.
            .onChange(of: model.pip.on, initial: true) { model.showSecondByPlayer() }
    }

    private func line(_ text: String, _ look: SubtitleLook, _ one: CGFloat) -> some View {
        SubtitleWords(text: text, look: look, one: one, scale: model.secondScale, asDrawn: true)
            .frame(maxWidth: .infinity, alignment: look.alignX == "left" ? .leading : look.alignX == "right" ? .trailing : .center)
            .padding(.horizontal, 25 * one)
    }
}
