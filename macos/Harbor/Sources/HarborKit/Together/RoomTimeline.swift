// The shared timeline (timeline.ts, sync-health.ts, who-paused.ts): "at this moment the film was at
// this position, moving at this rate". Everyone works out where they should be from the same anchor
// instead of chasing positions.

public struct RoomAnchor: Hashable, Sendable {
    public var position: Double
    public var startedAt: Double
    public var rate: Double
    public var playing: Bool
    public var buffering = false

    /// Never reckoned further than this from one anchor.
    static let maxAge = 30.0

    /// `playAt` delays the start, the host's own reading beats the time it arrived, and a host that
    /// is loading stands still.
    public init(_ s: RoomState, stalled: Bool = false) {
        position = s.position
        startedAt = max(s.sampledAt ?? s.updatedAt, s.playAt ?? 0)
        rate = safeRate(s.speed)
        playing = s.playing && s.buffering != true && !stalled
    }

    public init(position: Double, startedAt: Double, rate: Double, playing: Bool, buffering: Bool = false) {
        self.position = position; self.startedAt = startedAt; self.rate = rate; self.playing = playing; self.buffering = buffering
    }

    /// Where the film should be at `now`.
    public func at(_ now: Double, duration: Double = 0) -> Double {
        let age = min(Self.maxAge, max(0, (now - startedAt) / 1000))
        let pos = position + (playing ? age * rate : 0)
        return duration > 0 ? min(pos, max(0, duration - 0.25)) : pos
    }

    /// Where to jump so that playback is on the timeline once the jump is done.
    func target(_ now: Double, duration: Double) -> Double {
        let to = at(now) + (playing ? RoomSync.lookahead * rate : 0)
        return duration > 0 ? min(to, max(0, duration - 0.25)) : to
    }

    enum Change { case none, state, position }

    /// What differs between playback now and what the room was last told.
    static func change(_ last: RoomAnchor?, _ now: RoomAnchor, at: Double) -> Change {
        guard let last else { return .state }
        if last.playing != now.playing || last.buffering != now.buffering || abs(last.rate - now.rate) > 0.001 { return .state }
        return jumped(last, now, at: at) ? .position : .none
    }

    /// Someone skipped: playback is not where the anchor says it should be by now.
    static func jumped(_ last: RoomAnchor?, _ now: RoomAnchor, at: Double) -> Bool {
        guard let last else { return false }
        return abs(now.position - last.at(at)) > 0.5
    }
}

func safeRate(_ r: Double?) -> Double { if let r, r.isFinite, r > 0 { r } else { 1 } }

public enum RoomSync {
    /// The seconds a jump takes to take effect.
    static let lookahead = 0.4
    static let pauseSnap = 0.1
    static let resumeSeek = 1.0
    static let jump = 10.0

    enum Correction: Equatable { case none, nudge(Double), seek }

    /// How a viewer closes a gap (positive: behind): by up to five per cent of speed, or by a jump.
    static func correct(gap: Double, nudging: Bool) -> Correction {
        let size = abs(gap)
        if size >= 3 { return .seek }
        if size < (nudging ? 0.04 : 0.15) { return .none }
        // Half the gap per second of playback.
        return .nudge(1 + max(-0.05, min(0.05, gap * 0.5)))
    }

    struct Sample { var position: Double; var at: Double; var playing: Bool }

    /// Hosts older than the loading report go on saying "playing" from one spot while they wait.
    static func stalled(_ first: Sample?, _ next: Sample) -> Bool {
        guard let first, first.playing, next.playing else { return false }
        return next.at - first.at >= 900 && abs(next.position - first.position) < stillWithin
    }
    static let stillWithin = 0.25

    /// What a guest tells the room of its distance from the host: nothing when nobody could tell.
    static func reported(_ offset: Double) -> Double {
        !offset.isFinite || abs(offset) < 1 ? 0 : (offset * 2).rounded() / 2
    }
}

/// How a person's playback compares with the host's, in people's words.
public enum RoomHealth: Hashable, Sendable {
    case inSync, loading, behind(Int), ahead(Int)

    public init(loading: Bool, offset: Double?) {
        if loading { self = .loading; return }
        guard let offset, offset.isFinite, abs(offset) >= 1 else { self = .inSync; return }
        let s = max(1, Int(abs(offset).rounded()))
        self = offset < 0 ? .behind(s) : .ahead(s)
    }

    /// Loading, or so far off that the room should notice.
    public var needsAttention: Bool {
        switch self {
        case .inSync: false
        case .loading: true
        case .behind(let s), .ahead(let s): s >= 3
        }
    }
}

extension RoomState {
    /// Whose pause it is. One nobody asked for marks no one.
    public var pausedBy: String? {
        guard !playing, buffering != true, let cause, cause.action == .pause else { return nil }
        return cause.by
    }
}
