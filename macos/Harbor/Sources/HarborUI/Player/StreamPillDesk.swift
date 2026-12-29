import HarborKit
import SwiftUI

/// The question about a source that takes long, or that may be the wrong one.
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
