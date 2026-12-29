import AppKit
import HarborKit
import SwiftUI

/// The previous or the next title, seen while the pointer is at that edge of the big picture.
struct HeroArrow: View {
    let symbol: String
    let words: String
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                .shadow(color: .black.opacity(0.8), radius: 5, y: 2)
                .frame(width: 56, height: 56)
                .opacity(over ? 1 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(Sinks())
        .onHover { h in withAnimation(Motion.quick) { over = h } }
        .help(words)
        .accessibilityLabel(words)
    }

    private struct Sinks: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1).animation(Motion.quick, value: configuration.isPressed)
        }
    }
}

/// How many titles there are, and how much of the current one's time has gone (hero-dots.tsx).
struct HeroMarkers: View {
    let count: Int
    let at: Int
    /// The time is running.
    let runs: Bool
    /// The marker fills; without movement it is simply full.
    let fills: Bool
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in Marker(on: i == at, runs: runs, fills: fills, words: tr("Slide {n}", ["n": i + 1])) { pick(i) } }
        }
    }

    private struct Marker: View {
        let on: Bool, runs: Bool, fills: Bool, words: String
        let press: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: press) {
                Capsule().fill(on ? Theme.ink.opacity(0.38) : Theme.inkMuted.opacity(over ? 1 : 0.7))
                    .overlay { if on { if fills { TimeFill(runs: runs, period: HeroView.period) } else { Theme.ink } } }
                    .clipShape(Capsule())
                    .frame(width: on ? 48 : 24, height: 6)
                    .padding(.horizontal, 5).frame(height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { over = $0 }
            .animation(Motion.quick, value: over)
            .accessibilityLabel(words)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// Fills over `period` seconds of running time. Moved by the window server alone: nothing of the app
/// is drawn for it.
private struct TimeFill: NSViewRepresentable {
    let runs: Bool
    let period: Double
    @Environment(\.layoutDirection) private var direction

    func makeNSView(context: Context) -> Bar { Bar() }
    func updateNSView(_ bar: Bar, context: Context) { bar.set(runs: runs, period: period, fromRight: direction == .rightToLeft) }

    final class Bar: NSView {
        private let fill = CALayer()
        private var runs = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            fill.backgroundColor = NSColor(Theme.ink).cgColor
            fill.transform = CATransform3DMakeScale(0, 1, 1)
            layer?.addSublayer(fill)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.bounds = CGRect(origin: .zero, size: bounds.size)
            fill.position = CGPoint(x: fill.anchorPoint.x * bounds.width, y: bounds.midY)
            CATransaction.commit()
        }

        func set(runs: Bool, period: Double, fromRight: Bool) {
            let side: CGFloat = fromRight ? 1 : 0
            if fill.anchorPoint.x != side { fill.anchorPoint.x = side; needsLayout = true }
            guard runs != self.runs else { return }
            self.runs = runs
            let shown = (fill.presentation()?.value(forKeyPath: "transform.scale.x") as? Double) ?? 0
            let gone = min(max(fill.animation(forKey: "time") == nil ? fill.transform.m11 : shown, 0), 1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.removeAnimation(forKey: "time")
            fill.transform = CATransform3DMakeScale(runs ? 1 : gone, 1, 1)
            CATransaction.commit()
            guard runs, gone < 1 else { return }
            let a = CABasicAnimation(keyPath: "transform.scale.x")
            a.fromValue = gone
            a.toValue = 1
            a.duration = (1 - gone) * period
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 15)
            fill.add(a, forKey: "time")
        }
    }
}
