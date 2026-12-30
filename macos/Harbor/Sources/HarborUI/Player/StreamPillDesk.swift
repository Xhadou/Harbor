import HarborKit
import SwiftUI

/// What is said about a source that takes long or has failed.
extension PlayerModel {
    /// Read off the clock at every tick, and only said when it changed.
    func lookAtPill(waited: Double) {
        let waits = awaitingFrame && failure == nil && request.isRemote && home == nil && !kid && !pip.on && !inLobby && !state.ended && live?.covers != true && swarm?.phase != Swarm.Phase.none
        let next = waits && !pillGone && (request.isChannel || request.hasOthers) ? StreamPill.at(waited: waited, failed: brokeDown, together: party?.shared == true) : nil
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
        guard request.isRemote, home == nil, request.hasOthers, !request.isLive else { return close() }
        chooseSource()
    }
}
