package app.harbor.tv

/*
 * When the Up Next card comes up and how long it counts (the Mac's src/lib/player/up-next.ts):
 * with the credits as they start, else in the episode's last moments. The player owns the tick
 * and the start of the next episode; the card only draws what it is given.
 */

/** An episode this short is a stub or a recap: it never moves on by itself (use-auto-next-episode.ts). */
internal const val STUB_MAX_MS = 150_000L

/** Auto-skip credits asked for them to go: the card then gives only a moment to say Keep watching. */
private const val AUTO_SKIP_COUNTDOWN_MS = 5_000L

/** The card from [showAtMs]; [countdownMs] to the next episode, or none when it doesn't start by itself. */
internal data class UpNextPlan(val showAtMs: Long, val countdownMs: Long?, val atCredits: Boolean)

/** The profile's nextEpisodeLeadSec: 0 is off, seconds when set, else 4% of the length within 15 to 45 s. */
internal fun nextEpisodeLeadMs(settingSec: Int, durationMs: Long): Long = when {
    settingSec == 0 -> 0L
    settingSec > 0 -> settingSec * 1000L
    else -> (durationMs * 0.04).toLong().coerceIn(15_000L, 45_000L)
}

/** Credits that start before the lead bring the card with them; otherwise it comes the lead before the end. */
internal fun upNextPlan(
    segments: List<SkipSegment>, durationMs: Long, leadMs: Long,
    hasNext: Boolean, autoPlay: Boolean, autoSkipOutro: Boolean,
): UpNextPlan? {
    if (!hasNext || leadMs <= 0 || durationMs < STUB_MAX_MS) return null
    // The merge already drops credits from the first half; a plan never trusts them either.
    val credits = segments.firstOrNull { it.kind == SkipKind.Outro && it.startMs >= durationMs / 2 && it.startMs < durationMs - leadMs }
    val showAt = credits?.startMs ?: (durationMs - leadMs).coerceAtLeast(0L)
    val countdown = when {
        !autoPlay -> null
        autoSkipOutro && credits != null -> minOf(AUTO_SKIP_COUNTDOWN_MS, leadMs, durationMs - showAt)
        else -> minOf(leadMs, durationMs - showAt)
    }
    return UpNextPlan(showAt, countdown, atCredits = credits != null)
}

/** From the mark to just before the end; a seek back before the mark takes it away until the mark comes again. */
internal fun upNextDue(plan: UpNextPlan, positionMs: Long, durationMs: Long) =
    positionMs >= plan.showAtMs && positionMs < durationMs - 500

/** What is left of the countdown, never past the file's end; null when the card doesn't count. */
internal fun upNextLeftMs(plan: UpNextPlan, positionMs: Long, durationMs: Long): Long? {
    val countdown = plan.countdownMs ?: return null
    return minOf(countdown - (positionMs - plan.showAtMs), durationMs - positionMs).coerceAtLeast(0L)
}

/** Credits the card is offered for: it is their skip, so neither the pill nor auto-skip takes them. */
internal fun cardStandsFor(s: SkipSegment, plan: UpNextPlan?) = plan != null && s.kind == SkipKind.Outro

/** Skipped by itself, as the profile asks, unless the card stands for it. */
internal fun autoSkips(s: SkipSegment, settings: SkipSettings, plan: UpNextPlan?) = settings.auto(s.kind) && !cardStandsFor(s, plan)
