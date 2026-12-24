import HarborKit
import SwiftUI

struct WhoPage: View {
    let model: PhoneModel
    @State private var asking: Profile?
    @Namespace private var faces

    var body: some View {
        ZStack {
            if let p = asking {
                PinPage(model: model, profile: p, faces: faces) { withAnimation(Motion.screen) { asking = nil } }.transition(.opacity)
            } else {
                ScrollView {
                    VStack(spacing: 40) {
                        Text(tr("Who's watching?")).font(.system(size: 30, weight: .bold))
                        CentredRows(cell: 132, gap: 24, lines: 28) {
                            ForEach(model.profiles, id: \.syncId) { p in
                                Button { choose(p) } label: {
                                    VStack(spacing: 12) {
                                        Face(profile: p, size: 104).matchedGeometryEffect(id: p.syncId, in: faces)
                                        HStack(spacing: 5) {
                                            Text(p.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                                            if model.pins.has(p.syncId) { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.inkSubtle) }
                                        }
                                    }
                                    .opacity(model.mayEnter(p) ? 1 : 0.35)
                                }
                                .buttonStyle(Pressed()).disabled(!model.mayEnter(p)).accessibilityLabel(p.name)
                            }
                        }
                        .frame(maxWidth: 620)
                        if model.profiles.contains(where: { !model.mayEnter($0) }) {
                            Text(verbatim: "Kids profiles aren't on the phone yet.").font(.system(size: 14)).foregroundStyle(Theme.inkSubtle)
                        }
                    }
                    .padding(.vertical, 24).frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom) {
                    Button(tr("Sign out")) { Task { await model.signOut() } }.font(.system(size: 15)).foregroundStyle(Theme.inkMuted).padding(16)
                }
                .transition(.opacity)
            }
        }
    }

    private func choose(_ p: Profile) {
        if model.pins.has(p.syncId) { withAnimation(Motion.screen) { asking = p } } else { model.enter(p) }
    }
}

/// Cells of one width in rows, each row in the middle: also the last one, which may not be full.
private struct CentredRows: Layout {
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

/// The profile's PIN. Wrong ones make the next wait, as everywhere else (PinGuard).
struct PinPage: View {
    let model: PhoneModel
    let profile: Profile
    let faces: Namespace.ID
    let back: () -> Void
    @State private var digits = ""
    @State private var wrong = 0
    @State private var waits = 0

    var body: some View {
        VStack(spacing: 26) {
            Face(profile: profile, size: 88).matchedGeometryEffect(id: profile.syncId, in: faces)
            Text(waits > 0 ? tr("Too many tries. Try again in {seconds}s.", ["seconds": waits]) : wrong > 0 && digits.isEmpty ? tr("Wrong PIN") : tr("Enter your PIN"))
                .font(.system(size: 18, weight: .semibold)).contentTransition(.opacity)
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(i < digits.count ? Theme.ink : .clear).stroke(Theme.ink.opacity(0.5), lineWidth: 1.5).frame(width: 14, height: 14)
                }
            }
            .modifier(Shake(turns: CGFloat(wrong))).animation(.linear(duration: 0.4), value: wrong)
            .accessibilityElement().accessibilityValue("\(digits.count)")
            VStack(spacing: 16) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["<", "0", "x"]], id: \.self) { row in
                    HStack(spacing: 24) { ForEach(row, id: \.self) { k in key(k) } }
                }
            }
            .disabled(waits > 0).opacity(waits > 0 ? 0.4 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.error, trigger: wrong)
        .task(id: wrong) {
            while !Task.isCancelled {
                waits = (model.pinGuard.waitMs(profile.syncId) + 999) / 1000
                if waits == 0 { break }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private func key(_ k: String) -> some View {
        Button {
            switch k {
            case "<": back()
            case "x": if !digits.isEmpty { digits.removeLast() }
            default: type(k)
            }
        } label: {
            Group {
                switch k {
                case "<": Image(systemName: "chevron.backward").font(.system(size: 20, weight: .semibold))
                case "x": Image(systemName: "delete.backward").font(.system(size: 20))
                default: Text(k).font(.system(size: 30, weight: .regular))
                }
            }
            .frame(width: 76, height: 76).background(k == "<" || k == "x" ? .clear : Theme.elevated, in: .circle).contentShape(Circle())
        }
        .buttonStyle(Pressed(scale: 0.9)).accessibilityLabel(k == "<" ? tr("Back") : k == "x" ? tr("Delete") : k)
    }

    private func type(_ k: String) {
        guard digits.count < 4 else { return }
        digits += k
        guard digits.count == 4 else { return }
        let pin = digits
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            if model.pinGuard.guarded(profile.syncId, verify: { model.pins.check(profile.syncId, pin) }) { model.enter(profile) } else { digits = ""; wrong += 1 }
        }
    }
}

private struct Shake: GeometryEffect {
    var turns: CGFloat
    var animatableData: CGFloat { get { turns } set { turns = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: sin(turns * .pi * 6) * 9, y: 0)) }
}
