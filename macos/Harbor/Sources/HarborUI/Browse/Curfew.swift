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
    @State private var hash: String?
    @State private var asking = false

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if asking, let hash {
                PinView(model: model, profile: kid, parent: ParentCheck(hash: hash, right: unlock, back: { set(false) })).transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    HarborMark(size: 56)
                    Text(tr("Time's up!")).font(.system(size: 44, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 24)
                    Text(tr("The ship is sailing away. Thanks for watching with Harbor, it's time to listen to your grown-ups."))
                        .font(.system(size: 16)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).lineSpacing(3)
                        .frame(maxWidth: 440).padding(.top, 16)
                    if hash == nil {
                        Text(tr("Ask a grown-up to switch profiles.")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).padding(.top, 22)
                    }
                    HStack(spacing: 12) {
                        if hash != nil { Button(tr("Keep watching")) { set(true) }.keyboardShortcut(.defaultAction) }
                        Button(tr("Switch profile"), action: model.switchProfile)
                    }
                    .buttonStyle(PillButton(large: true))
                    .padding(.top, 34)
                }
                .padding(48)
                .transition(.opacity)
            }
        }
        .task { hash = await model.vault.parentPin(kid.syncId) }
    }

    private func set(_ on: Bool) { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { asking = on } }
}

/// A grown-up's PIN asked for in a child's profile, for something other than leaving it.
struct ParentCheck {
    let hash: String
    let right: () -> Void
    let back: () -> Void
}
