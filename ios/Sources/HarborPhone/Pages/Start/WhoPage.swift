import HarborKit
import SwiftUI

struct WhoPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                Text(tr("Who's watching?")).font(.largeTitle.bold()).multilineTextAlignment(.center)
                CentredRows(cell: 132, gap: 24, lines: 28) {
                    ForEach(app.profiles, id: \.syncId) { p in
                        Button { app.choose(p) } label: {
                            VStack(spacing: 12) {
                                Face(profile: p, size: 104)
                                HStack(spacing: 5) {
                                    Text(p.name).font(.callout.weight(.medium)).lineLimit(1)
                                    if app.hasPin(p) { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.inkSubtle) }
                                }
                            }
                        }
                        .buttonStyle(.sinks).accessibilityLabel(p.name)
                    }
                }
                .frame(maxWidth: 620)
            }
            .padding(.vertical, 24).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).padding(.horizontal, 28)
    }
}

/// Cells of one width in rows, each row in the middle: also the last one, which may not be full.
struct CentredRows: Layout {
    let cell: CGFloat, gap: CGFloat, lines: CGFloat

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(cells: ArraySlice<LayoutSubview>, height: CGFloat)] {
        let all = Array(views), n = max(1, Int((width + gap) / (cell + gap)))
        return stride(from: 0, to: all.count, by: n).map { i in
            let part = all[i..<min(i + n, all.count)]
            return (part, part.map { $0.sizeThatFits(.init(width: cell, height: nil)).height }.max() ?? 0)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: cell, height: 0)).width, r = rows(width, subviews)
        return CGSize(width: width, height: r.map(\.height).reduce(0, +) + lines * CGFloat(max(0, r.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let n = CGFloat(row.cells.count)
            var x = bounds.midX - (n * cell + (n - 1) * gap) / 2
            for v in row.cells { v.place(at: CGPoint(x: x + cell / 2, y: y), anchor: .top, proposal: .init(width: cell, height: row.height)); x += cell + gap }
            y += row.height + lines
        }
    }
}

struct PinPage: View {
    let profile: Profile
    @Environment(AppModel.self) private var app
    @State private var digits = ""
    @State private var wrong = 0
    @State private var waits = 0

    var body: some View {
        VStack(spacing: 26) {
            Face(profile: profile, size: 88)
            Text(waits > 0 ? tr("Too many tries. Try again in {seconds}s.", ["seconds": waits]) : wrong > 0 && digits.isEmpty ? tr("Wrong PIN") : tr("Enter your PIN")).font(.headline).contentTransition(.opacity)
            HStack(spacing: 18) { ForEach(0..<4, id: \.self) { i in Circle().fill(i < digits.count ? Theme.ink : .clear).stroke(Theme.ink.opacity(0.5), lineWidth: 1.5).frame(width: 14, height: 14) } }
                .modifier(Shake(turns: CGFloat(wrong))).animation(.linear(duration: 0.4), value: wrong).accessibilityElement().accessibilityValue("\(digits.count)")
            VStack(spacing: 16) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["<", "0", "x"]], id: \.self) { row in HStack(spacing: 24) { ForEach(row, id: \.self) { key($0) } } }
            }
            .environment(\.layoutDirection, .leftToRight).disabled(waits > 0).opacity(waits > 0 ? 0.4 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.error, trigger: wrong)
        .task(id: wrong) {
            while !Task.isCancelled {
                waits = (app.pinWaitMs(profile) + 999) / 1000
                if waits == 0 { break }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func key(_ k: String) -> some View {
        Button {
            switch k {
            case "<": app.cancelPin()
            case "x": if !digits.isEmpty { digits.removeLast() }
            default: type(k)
            }
        } label: {
            Group {
                switch k {
                case "<": Image(systemName: "chevron.backward").font(.title3.weight(.semibold))
                case "x": Image(systemName: "delete.backward").font(.title3)
                default: Text(verbatim: k).font(.title)
                }
            }
            .frame(width: 76, height: 76).background(k == "<" || k == "x" ? .clear : Theme.elevated, in: .circle).contentShape(.circle)
        }
        .buttonStyle(Sinks(to: 0.9)).accessibilityLabel(k == "<" ? tr("Back") : k == "x" ? tr("Delete") : k)
    }

    private func type(_ k: String) {
        guard digits.count < 4 else { return }
        digits += k
        guard digits.count == 4 else { return }
        let pin = digits
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            if app.tryPin(profile, pin) != .right { digits = ""; wrong += 1 }
        }
    }
}

private struct Shake: GeometryEffect {
    var turns: CGFloat
    var animatableData: CGFloat { get { turns } set { turns = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: sin(turns * .pi * 6) * 9, y: 0)) }
}
