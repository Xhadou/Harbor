import Foundation

/// What is said over the loader when a source is slow or has failed once (use-stream-pill.ts).
public enum StreamPill: Hashable, Sendable {
    case stalled, failed
    /// "Does this stream look right?", once a launch, after a moment of play.
    case check

    /// `waited`: seconds since the source was asked for. `failed`: it broke down, and is tried once more.
    public static func at(waited: Double, failed: Bool, together: Bool) -> StreamPill? {
        if failed, waited > 2.5 { return .failed }
        return waited > 50 && !together ? .stalled : nil
    }
}

/// Whether the first film of a launch is asked about, and for how long the question stays (use-stream-switcher.ts, stream-check-pill.tsx).
public enum StreamCheck {
    public static let from = 1.5, stays = 5.5

    public static func due(at seconds: Double, playing: Bool, live: Bool, remote: Bool, kid: Bool) -> Bool {
        playing && seconds >= from && remote && !live && !kid
    }
}

/// Peers that give nothing yet are said to be slow after this many seconds (auto-play-transition.tsx).
public enum PeerPatience { public static let slow = 25.0 }
