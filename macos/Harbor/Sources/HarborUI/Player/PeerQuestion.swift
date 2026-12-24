import HarborKit
import SwiftUI

/// Asked before a source comes from other viewers' computers, until the profile says not to
/// (p2p-confirm-modal.tsx).
struct PeerQuestion {
    let source: ParsedStream
    let go: () -> Void
}

extension AppModel {
    /// Whether this may start by itself: from peers only when the profile said so, or for the title it said so of.
    func mayStart(_ s: ParsedStream) -> Bool {
        SourceRoute.startsItself(s, by: extras.debrids.desk.slugs, torrents: extras.debrids.torrents, consent: flag("p2pAutoConsent"))
    }

    /// Picked by hand: goes on at once, or after the question.
    func asking(_ s: ParsedStream, _ go: @escaping () -> Void) {
        if !SourceRoute.asks(s, by: extras.debrids.desk.slugs, torrents: extras.debrids.torrents, consent: flag("p2pAutoConsent")) { return go() }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { peerQuestion = PeerQuestion(source: s, go: go) }
    }

    func answerPeers(_ yes: Bool, always: Bool = false) {
        guard let q = peerQuestion else { return }
        withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { peerQuestion = nil }
        guard yes else { return }
        if always { change("p2pAutoConsent", true) }
        nextFrame(q.go)
    }
}
