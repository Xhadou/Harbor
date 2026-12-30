import Foundation

/// What is said over the loader when a source is slow or has failed once (use-stream-pill.ts).
public enum StreamPill: Hashable, Sendable {
    case stalled, failed

    /// `waited`: seconds since the source was asked for. `failed`: it broke down, and is tried once more.
    public static func at(waited: Double, failed: Bool, together: Bool) -> StreamPill? {
        if failed, waited > 2.5 { return .failed }
        return waited > 50 && !together ? .stalled : nil
    }
}

/// Peers that give nothing yet are said to be slow after this many seconds (auto-play-transition.tsx).
public enum PeerPatience { public static let slow = 25.0 }
