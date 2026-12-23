import HarborKit
import SwiftUI

extension PlayerModel {
    /// Read off the clock at every tick, and only said when it changed.
    func lookAtPill(waited: Double) {
        let waits = awaitingFrame && failure == nil && request.isRemote && home == nil && !kid && !pip.on && !inLobby && !state.ended && live?.covers != true && swarm?.phase != Swarm.Phase.none
        let next = waits && !pillGone && (request.isChannel || request.hasOthers) ? StreamPill.at(waited: waited, failed: brokeDown, together: party != nil) : nil
        if next != pill { withAnimation(Motion.quick) { pill = next } }
        let slow = awaitingFrame && swarm != nil && waited > PeerPatience.slow
        if slow != slowPeers { withAnimation(Motion.quick) { slowPeers = slow } }
    }

    func dismissPill() { pillGone = true; withAnimation(.easeOut(duration: 0.22)) { pill = nil } }

    func pickAnother() {
        dismissPill()
        if let live { live.show() } else { chooseSource() }
    }

    /// Cancel while it is still on its way: the list stands where the player was, to pick another from.
    func cancelToList() {
        guard request.isRemote, home == nil, request.hasOthers, !request.isLive, let app else { return close() }
        app.putList(for: request)
        close()
    }
}

/// "Stream is taking a while", over the loader, with a way out of it (stream-check-pill.tsx).
struct StreamPillView: View {
    let model: PlayerModel

    var body: some View {
        if let p = model.pill {
            let live = model.request.isChannel, stalled = p == .stalled
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(stalled ? Color(hex: 0xF5A524) : Color(hex: 0xFF5F57))
                Text(live ? stalled ? tr("Channel is taking a while") : tr("Channel won't load") : stalled ? tr("Stream is taking a while") : tr("Stream failed to load"))
                    .font(.system(size: 13, weight: .semibold)).contentTransition(.opacity)
                HStack(spacing: 6) {
                    button(tr("Dismiss"), main: false, model.dismissPill)
                    button(live ? tr("Other sources") : tr("Pick another"), main: true, model.pickAnother)
                }
                .padding(.leading, 4)
            }
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 6).frame(height: 44)
            .background(Color(hex: 0x1C1C20).opacity(0.66), in: .capsule).background(.ultraThinMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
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
