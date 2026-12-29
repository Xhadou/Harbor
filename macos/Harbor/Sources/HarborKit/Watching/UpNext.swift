// When the Up Next card comes up and how long it counts (the Mac's src/lib/player/up-next.ts):
// with the credits as they start, else in the episode's last moments. The player owns the tick
// and the start of the next episode; the card only draws what it is given.

/// An episode this short is a stub or a recap: it never moves on by itself (use-auto-next-episode.ts).
public let stubMaxMs = 150_000

/// Auto-skip credits asked for them to go: the card then gives only a moment to say Keep watching.
private let autoSkipCountdownMs = 5_000

/// The card from `showAtMs`; `countdownMs` to the next episode, or none when it doesn't start by itself.
public struct UpNextPlan: Hashable, Sendable {
    public var showAtMs: Int
    public var countdownMs: Int?
    public var atCredits: Bool

    public init(showAtMs: Int, countdownMs: Int?, atCredits: Bool) {
        self.showAtMs = showAtMs; self.countdownMs = countdownMs; self.atCredits = atCredits
    }
}

/// The profile's nextEpisodeLeadSec: 0 is off, seconds when set, else 4% of the length within 15 to 45 s.
public func nextEpisodeLeadMs(settingSec: Int, durationMs: Int) -> Int {
    if settingSec == 0 { return 0 }
    if settingSec > 0 { return settingSec * 1000 }
    return min(max(Int(kotlin: Double(durationMs) * 0.04), 15_000), 45_000)
}

/// Credits that start before the lead bring the card with them; otherwise it comes the lead before the end.
public func upNextPlan(
    segments: [SkipSegment], durationMs: Int, leadMs: Int, hasNext: Bool, autoPlay: Bool, autoSkipOutro: Bool
) -> UpNextPlan? {
    if !hasNext || leadMs <= 0 || durationMs < stubMaxMs { return nil }
    // The merge already drops credits from the first half; a plan never trusts them either.
    let credits = segments.first { $0.kind == .outro && $0.startMs >= durationMs / 2 && $0.startMs < durationMs - leadMs }
    let showAt = credits?.startMs ?? max(durationMs - leadMs, 0)
    let countdown: Int?
    if !autoPlay {
        countdown = nil
    } else if autoSkipOutro && credits != nil {
        countdown = min(autoSkipCountdownMs, leadMs, durationMs - showAt)
    } else {
        countdown = min(leadMs, durationMs - showAt)
    }
    return UpNextPlan(showAtMs: showAt, countdownMs: countdown, atCredits: credits != nil)
}

/// From the mark to just before the end; a seek back before the mark takes it away until the mark comes again.
public func upNextDue(_ plan: UpNextPlan, positionMs: Int, durationMs: Int) -> Bool {
    positionMs >= plan.showAtMs && positionMs < durationMs - 500
}

/// What is left of the countdown, never past the file's end; null when the card doesn't count.
public func upNextLeftMs(_ plan: UpNextPlan, positionMs: Int, durationMs: Int) -> Int? {
    guard let countdown = plan.countdownMs else { return nil }
    return max(min(countdown - (positionMs - plan.showAtMs), durationMs - positionMs), 0)
}

/// Credits the card is offered for: it is their skip, so neither the pill nor auto-skip takes them.
public func cardStandsFor(_ s: SkipSegment, plan: UpNextPlan?) -> Bool { plan != nil && s.kind == .outro }

/// Skipped by itself, as the profile asks, unless the card stands for it.
public func autoSkips(_ s: SkipSegment, settings: SkipSettings, plan: UpNextPlan?) -> Bool {
    settings.auto(s.kind) && !cardStandsFor(s, plan: plan)
}
