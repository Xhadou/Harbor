import CoreText
import HarborKit
import HarborPlayer
import SwiftUI

/// Words drawn as mpv draws its own: `one` is one of the 720 lines it measures by.
struct SubtitleWords: View {
    let text: String
    let look: SubtitleLook
    let one: CGFloat
    /// Against the size the viewer chose.
    var scale = 1.0
    /// As tall as mpv's own letters, whose size counts a whole line and not the letter.
    var asDrawn = false

    var body: some View {
        let box = look.style == "box", edge = look.style == "outline" ? look.borderSize * one : 0
        words(Color(css: look.color))
            .background {
                ForEach(0..<(edge > 0 ? 16 : 0), id: \.self) { i in
                    let a = Double(i) / 16 * 2 * .pi
                    words(Color(css: look.borderColor)).offset(x: cos(a) * edge, y: sin(a) * edge)
                }
            }
            .shadow(color: .black.opacity(look.style == "shadow" ? 0.95 : 0), radius: 1.2 * one, x: 1.4 * one, y: 1.4 * one)
            .padding(.horizontal, box ? 8 * one : 0).padding(.vertical, box ? 4 * one : 0)
            .background(Color(css: look.boxColor).opacity(box ? look.boxOpacity : 0))
            .opacity(look.opacity)
    }

    private var size: CGFloat {
        let whole = min(4, max(0.4, look.size / 32)) * 32 * one * scale
        guard asDrawn else { return whole }
        let f = CTFontCreateWithName(look.family as CFString, 100, nil), line = CTFontGetAscent(f) + CTFontGetDescent(f)
        return line > 0 ? whole * 100 / line : whole
    }

    private func words(_ color: Color) -> some View {
        Text(text)
            .font(.custom(look.family, fixedSize: size).weight(look.bold ? .bold : .regular))
            .kerning(look.spacing * one)
            .foregroundStyle(color)
            .multilineTextAlignment(look.alignX == "left" ? .leading : look.alignX == "right" ? .trailing : .center)
    }
}

/// The second subtitle. mpv has one size for both, so this one is drawn here at the viewer's own.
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
