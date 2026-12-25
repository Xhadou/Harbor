import HarborKit
import SwiftUI

/// A child's daily limit (`CurfewCount`): once it is used up the player closes and the app is covered.
struct CurfewGuard: ViewModifier {
    let model: AppModel
    @State private var count: CurfewCount

    init(model: AppModel) { self.model = model; _count = State(initialValue: CurfewCount(model)) }

    func body(content: Content) -> some View {
        let kid = count.kid, over = count.over
        content
            .disabled(over)
            .accessibilityHidden(over)
            .overlay {
                if over, let kid {
                    CurfewView(model: model, kid: kid) { count.unlock(kid) }.transition(.opacity)
                }
            }
            .animation(Motion.pick(Motion.screen, reduce: model.reduceMotion), value: over)
            .onChange(of: over && model.playback != nil, initial: true) { _, on in if on { model.closePlayer() } }
            .task(id: kid?.syncId) { if let kid { await count.run(kid) } }
    }
}

private struct CurfewView: View {
    let model: AppModel
    let kid: Profile
    let unlock: () -> Void
    /// What the parent's PIN is asked for.
    private enum Wish { case stay, leave }
    @State private var wish: Wish?

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if let wish {
                PinPad(model: model, profile: kid, title: tr("Parent PIN"),
                       note: wish == .stay ? tr("Ask a grown-up to enter the parent PIN.") : tr("A parent's PIN is needed to leave the kids profile."),
                       done: { if wish == .stay { unlock() } else { leave() } }, cancel: { set(nil) })
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    HarborMark(size: 56)
                    Text(tr("Time's up!")).font(.system(size: 44, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 24)
                    Text(tr("The ship is sailing away. Thanks for watching with Harbor, it's time to listen to your grown-ups."))
                        .font(.system(size: 16)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3)
                        .frame(maxWidth: 440).padding(.top, 16)
                    if !guarded {
                        Text(tr("Ask a grown-up to switch profiles.")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).padding(.top, 22)
                    }
                    HStack(spacing: 12) {
                        if guarded { Button(tr("Keep watching")) { set(.stay) }.keyboardShortcut(.defaultAction) }
                        Button(tr("Switch profile"), action: { if guarded { set(.leave) } else { leave() } })
                    }
                    .buttonStyle(PillButton(large: true))
                    .padding(.top, 34)
                }
                .padding(48)
                .transition(.opacity)
            }
        }
    }

    private var guarded: Bool { model.hasParentPin(kid) }

    private func leave() {
        model.center.asksParent = true // asked and answered here
        model.switchProfile()
    }

    private func set(_ to: Wish?) { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { wish = to } }
}
