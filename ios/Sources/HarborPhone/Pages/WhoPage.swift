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
                VStack(spacing: 40) {
                    Text(tr("Who's watching?")).font(.system(size: 30, weight: .bold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 24)], spacing: 28) {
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
                    .frame(maxWidth: 520)
                    if model.profiles.contains(where: { !model.mayEnter($0) }) {
                        Text(verbatim: "Kids profiles aren't on the phone yet.").font(.system(size: 14)).foregroundStyle(Theme.inkSubtle)
                    }
                }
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
