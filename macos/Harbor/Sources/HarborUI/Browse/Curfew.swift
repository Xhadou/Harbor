import HarborKit
import SwiftUI

/// A child's daily limit (curfew-guard.tsx): the player's open time is counted on this device, and
/// once it is used up the player closes and the app is covered until a grown-up says otherwise or
/// the next day comes.
struct CurfewGuard: ViewModifier {
    let model: AppModel
    @State private var record = CurfewRecord(day: "", seconds: 0, unlocked: false)

    private var kid: Profile? { model.phase == .main ? model.active.flatMap { $0.kid && ($0.curfewMinutes ?? 0) > 0 ? $0 : nil } : nil }

    func body(content: Content) -> some View {
        let kid = kid
        let over = kid.map { record.day == Self.today() && curfewReached($0.curfewMinutes, record) } ?? false
        content
            .disabled(over)
            .accessibilityHidden(over)
            .overlay {
                if over, let kid {
                    CurfewView(model: model, kid: kid) { keep(kid) { $0.unlocked = true } }.transition(.opacity)
                }
            }
            .animation(Motion.pick(Motion.screen, reduce: model.reduceMotion), value: over)
            .onChange(of: over && model.playback != nil, initial: true) { _, on in if on { model.closePlayer() } }
            .task(id: kid?.syncId) {
                guard let kid else { return }
                record = Self.read(model.store, kid)
                while (try? await Task.sleep(for: .seconds(1))) != nil {
                    if model.playback != nil, !curfewReached(kid.curfewMinutes, record) { keep(kid) { $0.seconds += 1 } } else if record.day != Self.today() { record = Self.read(model.store, kid) }
                }
            }
    }

    private func keep(_ kid: Profile, _ change: (inout CurfewRecord) -> Void) {
        var next = Self.read(model.store, kid)
        change(&next)
        model.store.set(next.write(), for: "curfew.\(kid.syncId)")
        record = next
    }

    private static func read(_ store: Store, _ kid: Profile) -> CurfewRecord { .read(store.string("curfew.\(kid.syncId)"), today: today()) }

    static func today(_ date: Date = Date()) -> String {
        let d = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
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
