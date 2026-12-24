import HarborKit
import SwiftUI

extension PlayerModel {
    /// Read off the clock at every tick, and only said when it changed.
    func lookAtPill(waited: Double) {
        let waits = awaitingFrame && failure == nil && request.isRemote && home == nil && !kid && !pip.on && !inLobby && !state.ended && live?.covers != true && swarm?.phase != Swarm.Phase.none
        let next = waits && !pillGone && (request.isChannel || request.hasOthers) ? StreamPill.at(waited: waited, failed: brokeDown, together: party?.shared == true) : nil
        let shown = next ?? askWhetherRight()
        if shown != pill { withAnimation(Motion.quick) { pill = shown } }
        let slow = awaitingFrame && swarm != nil && waited > PeerPatience.slow
        if slow != slowPeers { withAnimation(Motion.quick) { slowPeers = slow } }
    }

    /// Asked once a launch, over the first film that has played for a moment.
    private static var asked = false

    private func askWhetherRight() -> StreamPill? {
        if !Self.asked, request.hasOthers, StreamCheck.due(at: state.position, playing: !awaitingFrame && !resting && !state.buffering && !state.ended, live: request.isLive, remote: request.isRemote, kid: kid) {
            Self.asked = true
            check = HideClock(lasting: StreamCheck.stays, now: Date())
        }
        if check?.over(Date()) == true || end.on { check = nil }
        return check != nil && !pip.on && !inLobby && !cast.onScreen && tools.panel != .sources ? .check : nil
    }

    func looksRight() { check = nil; withAnimation(.easeOut(duration: 0.22)) { pill = nil } }

    /// Another source for a film that plays: the list stands over it, and the film goes on.
    func pickAnotherHere() {
        looksRight()
        tools.toggle(.sources, from: .sources)
        activity()
    }

    func dismissPill() { pillGone = true; withAnimation(.easeOut(duration: 0.22)) { pill = nil } }

    func pickAnother() {
        dismissPill()
        if let live { live.show() } else { chooseSource() }
    }

    /// Cancel while it is still on its way: the list stands where the player was, to pick another from.
    func cancelToList() {
        guard request.isRemote, home == nil, request.hasOthers, !request.isLive else { return close() }
        chooseSource()
    }
}

/// "Stream is taking a while", over the loader, with a way out of it (stream-check-pill.tsx).
struct StreamPillView: View {
    let model: PlayerModel

    var body: some View {
        if let p = model.pill {
            let live = model.request.isChannel, stalled = p == .stalled, check = p == .check
            HStack(spacing: 10) {
                Image(systemName: check ? "checkmark" : "exclamationmark.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(check ? .white : stalled ? Color(hex: 0xF5A524) : Color(hex: 0xFF5F57))
                    .contentTransition(.symbolEffect(.replace))
                Text(check ? tr("Does this stream look right?") : live ? stalled ? tr("Channel is taking a while") : tr("Channel won't load") : stalled ? tr("Stream is taking a while") : tr("Stream failed to load"))
                    .font(.system(size: 13, weight: .semibold)).contentTransition(.opacity)
                HStack(spacing: 6) {
                    button(check ? tr("Looks good") : tr("Dismiss"), main: false, check ? model.looksRight : model.dismissPill)
                    button(live ? tr("Other sources") : tr("Pick another"), main: true, check ? model.pickAnotherHere : model.pickAnother)
                }
                .padding(.leading, 4)
            }
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 6).frame(height: 44)
            .background(Color(hex: 0x1C1C20).opacity(0.66), in: .capsule).background(.ultraThinMaterial, in: .capsule)
            .overlay(alignment: .bottom) { if check { TimeLine(model: model).transition(.opacity) } }
            .clipShape(.capsule)
            .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
            .onHover { on in model.check?.hold(on, now: Date()) }
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityElement(children: .contain)
            .transition(.opacity.combined(with: .offset(y: -10)))
        }
    }

    private func button(_ label: String, main: Bool, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            Text(label).font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                .foregroundStyle(main ? .black : .white.opacity(0.8)).background(main ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.08)), in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Drains while the question waits for an answer, and stands still under the pointer.
private struct TimeLine: View {
    let model: PlayerModel
    @State private var left = 1.0

    var body: some View {
        Rectangle().fill(.white.opacity(0.45)).scaleEffect(x: left, anchor: .leading).frame(height: 2)
            .environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear(perform: run)
            .onChange(of: model.check?.held) { run() }
    }

    /// One animation over all the time that is left.
    private func run() {
        guard let clock = model.check else { return }
        let now = Date()
        withTransaction(Transaction(animation: nil)) { left = 1 - clock.filled(now) }
        guard !clock.held else { return }
        withAnimation(.linear(duration: clock.left(now))) { left = 0 }
    }
}
