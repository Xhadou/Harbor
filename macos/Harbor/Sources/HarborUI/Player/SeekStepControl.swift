import HarborKit
import SwiftUI

/// A jump button (seek-step-btn.tsx): pressed it jumps and the arrow turns with it; held, or with
/// the right button, it opens how far.
struct SeekStepControl: View {
    let model: PlayerModel
    let back: Bool
    @State private var turns = 0
    @State private var held = false
    @State private var opening: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var control: PlayerLayout.Control { back ? .seekBack : .seekForward }
    private var panel: PlayerTools.Panel { back ? .seekBack : .seekForward }
    private var step: Double { back ? model.seekBack : model.seekForward }

    var body: some View {
        let still = reduceMotion
        Button {
            if held { held = false; return }
            model.seek(by: back ? -step : step)
            turns += 1
        } label: {
            BarIcon(model: model, control: control, symbol: symbol, size: 21)
                .keyframeAnimator(initialValue: 0.0, trigger: turns) { icon, angle in icon.rotationEffect(.degrees(still ? 0 : angle)) } keyframes: { _ in
                    CubicKeyframe(back ? -40 : 40, duration: 0.18)
                    SpringKeyframe(0, duration: 0.3, spring: .bouncy)
                }
        }
        .buttonStyle(Pressed(lit: model.tools.panel == panel) { down in
            opening?.cancel()
            guard down else { return }
            held = false
            opening = Task {
                try? await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled else { return }
                held = true
                open()
            }
        })
        .secondClick { _ in open() }
        .help(tr("Hold for more options"))
        .accessibilityLabel(back ? tr("Back {n}s", ["n": Int(step)]) : tr("Forward {n}s", ["n": Int(step)]))
        .accessibilityAction(named: Text(tr("Hold for more options"))) { open() }
    }

    private func open() { model.tools.toggle(panel, from: control); model.activity() }

    /// The symbol with the step in it, where there is one for that many seconds.
    private var symbol: String {
        let base = back ? "gobackward" : "goforward"
        return [5, 10, 15, 30, 45, 60, 75, 90].contains(step) ? "\(base).\(Int(step))" : base
    }

    private struct Pressed: ButtonStyle {
        let lit: Bool
        let changed: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            BarButton(lit: lit).makeBody(configuration: configuration).onChange(of: configuration.isPressed) { _, on in changed(on) }
        }
    }
}

/// How far a jump button goes, and the arrow keys with it.
struct SeekStepPanel: View {
    let model: PlayerModel
    let back: Bool
    @State private var all = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: back ? tr("Back") : tr("Forward"))
            VStack(alignment: .leading, spacing: 12) {
                group(tr("Arrows"), back ? model.seekBack : model.seekForward, back ? "seekBackStepSec" : "seekForwardStepSec")
                PanelLine()
                group(tr("Shift + Arrows"), back ? model.seekShort : model.seekShortForward, back ? "seekBackStepShortSec" : "seekForwardStepShortSec")
                Button { withAnimation(Motion.quick) { all.toggle() } } label: {
                    HStack(spacing: 5) {
                        Text(all ? tr("Show less") : tr("All times"))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(all ? 180 : 0))
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
    }

    private func group(_ title: String, _ now: Double, _ key: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Typeface.caption).foregroundStyle(.white.opacity(0.55))
            FlowRow(spacing: 6) {
                ForEach(all ? Set(SeekStep.all + [Int(now)]).sorted() : SeekStep.usual(with: Int(now)), id: \.self) { n in
                    Chip(title: "\(n)s", on: n == Int(now)) { model.remember(key, JSON(n)); model.tools.closePanel() }
                }
            }
        }
    }
}
