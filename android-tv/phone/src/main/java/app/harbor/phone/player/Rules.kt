package app.harbor.phone.player

import kotlin.math.abs
import kotlin.math.roundToInt

/*
 * The player's rules that need neither Android nor a film to be right: taps, jumps, giving way to
 * another source, keeping the place, and what a film's end brings. Named as on the iPhone.
 */

/** Taps on the film: one shows or hides the controls, two on a side skip, and each further one adds to it. Times in ms. */
class TapSkips {
    enum class Side { Back, Middle, Forward }

    sealed interface Act {
        /** The controls, if no second tap follows. */
        data object Waits : Act
        /** So many steps more, [total] in all. */
        data class Skips(val side: Side, val total: Int) : Act
    }

    var total = 0
        private set
    private var last: Pair<Side, Long>? = null

    fun tap(side: Side, now: Long): Act {
        val before = last
        last = side to now
        if (before == null || before.first != side || side == Side.Middle || now - before.second >= (if (total > 0) ROW else PAIR)) {
            total = 0
            return Act.Waits
        }
        total++
        return Act.Skips(side, total)
    }

    companion object {
        /** Between two taps, and between those of a row that already skips. */
        const val PAIR = 300L
        const val ROW = 800L

        fun side(x: Float, width: Float) = when { x < width * 0.38f -> Side.Back; x > width * 0.62f -> Side.Forward; else -> Side.Middle }
    }
}

/**
 * Jumps pressed one after another are one: they add up from where the first began, and the picture
 * is only fetched for where they end.
 */
class SeekRun {
    var target = 0L
        private set
    private var last: Long? = null

    /**
     * Takes a press, and says whether the film goes there at once: false while more are likely to
     * follow. The end itself is kept a second away, so a run doesn't end in the next episode.
     */
    fun press(by: Long, at: Long, duration: Long, now: Long): Boolean {
        val gap = last?.let { now - it } ?: Long.MAX_VALUE
        if (gap >= WINDOW) target = at
        target = (target + by).coerceIn(0, maxOf(duration - 1_000, target))
        last = now
        return gap >= REST
    }

    companion object {
        /** Without another press for this long the next one begins anew. */
        const val WINDOW = 1_200L
        /** Presses closer together than this wait for the last of them. */
        const val REST = 250L
    }
}

/** Where the line was let go: it stays there until the picture has come after it. */
class SeekHold(val target: Long, private val since: Long) {
    fun over(at: Long, now: Long) = abs(at - target) < 750 || now - since >= 2_500
}

/** Double speed for as long as a finger stays; never slower than what was set. */
fun heldSpeed(now: Float) = maxOf(2f, now)

/** When the film's place is written down: on every pause, and every half minute while it plays. */
class PlaceKeeper(private var saved: Long) {
    private var rested = false

    /** True where it is to be saved now. */
    fun tick(resting: Boolean, now: Long): Boolean {
        val stopped = resting && !rested
        rested = resting
        if (!stopped && (resting || now - saved < EVERY)) return false
        saved = now
        return true
    }

    fun saved(now: Long) { saved = now }

    companion object { const val EVERY = 30_000L }
}

/** The seconds of a child's day: one for each that the film is on screen or heard, however often it is looked at. */
class SecondsSeen {
    private var from: Long? = null

    fun due(seen: Boolean, now: Long): Boolean {
        val since = from
        if (!seen) { from = null; return false }
        if (since == null) { from = now; return false }
        if (now - since < 1_000) return false
        // What is left over counts for the next one; a phone that slept in between owes nothing.
        from = if (now - since < 2_000) since + 1_000 else now
        return true
    }
}

/** A film that has run for a minute is mended: the next break is a new one, not the same source failing again. */
class SteadyRun {
    private var from: Long? = null

    fun look(runs: Boolean, now: Long): Boolean {
        if (!runs) { from = null; return false }
        return now - (from ?: now.also { from = it }) >= WELL
    }

    companion object { const val WELL = 60_000L }
}

/** Sources of one video that didn't come up. Each gives way to the next, five times at most. */
class GiveWay {
    var times = 0
        private set
    private var video: String? = null
    private val failed = mutableSetOf<String>()

    /** The same film from the next source that hasn't failed, or null: then the player says so. */
    fun next(r: PlaybackRequest): PlaybackRequest? {
        begin(r)
        failed += r.source.key
        if (times >= MOST) return null
        val at = r.others.indexOfFirst { it.key !in failed }
        if (at < 0) return null
        times++
        return r.copy(source = r.others[at], others = r.others.drop(at + 1))
    }

    /** Another video starts with a clean slate; another source of the same one doesn't. */
    fun begin(r: PlaybackRequest) {
        if (video == r.videoId) return
        video = r.videoId; times = 0; failed.clear()
    }

    fun hasFailed(s: FilmSource) = s.key in failed

    companion object { const val MOST = 5 }
}

/** The next episode keeps to the release that plays now: the same group, else the same addon, else the best. */
fun sameRelease(list: List<FilmSource>, now: FilmSource): FilmSource? =
    list.firstOrNull { now.bingeGroup != null && it.bingeGroup == now.bingeGroup }
        ?: list.firstOrNull { now.addon != null && it.addon == now.addon }
        ?: list.firstOrNull()

/** A clip that stands where a film should be: a debrid service's "not cached yet", or "removed". */
object PlaceholderClip {
    /** Shorter than this: nothing is kept of it, and nothing follows it. */
    const val KEEPS_FROM = 150_000L

    fun tooShort(durationMs: Long) = durationMs in 1 until KEEPS_FROM

    fun standsIn(durationMs: Long, runtimeMinutes: Int?, anime: Boolean): Boolean {
        if (durationMs <= 0 || durationMs >= 180_000) return false
        val runtime = runtimeMinutes?.takeIf { it > 0 }?.times(60)
        if (runtime != null && runtime < 90) return false
        return !(anime && (runtime == null || runtime < 600))
    }
}

/** What a film's end brings. */
enum class FilmEnd {
    Next, Close,
    /** The last picture stays. */
    Stay;

    companion object {
        /** [nearEnd]: it was opened close to its end already. */
        fun of(durationMs: Long, hasNext: Boolean, autoPlay: Boolean, nearEnd: Boolean = false) = when {
            nearEnd -> Stay
            hasNext && autoPlay -> if (durationMs >= PlaceholderClip.KEEPS_FROM) Next else Stay
            else -> Close
        }
    }
}

/** It stopped well before its end: the connection broke, and is picked up again. */
fun endedEarly(positionMs: Long, durationMs: Long) = durationMs > 0 && positionMs.toDouble() / durationMs < 0.85

/** What is said over the loader when a source is slow or has failed once. */
enum class StreamPill {
    Stalled, Failed;

    companion object {
        fun at(waitedMs: Long, failed: Boolean) = when { failed && waitedMs > 2_500 -> Failed; waitedMs > 50_000 -> Stalled; else -> null }
    }
}

/** When "More like this" stands at a film's end. */
class EndScreenRule {
    enum class Step { None, Show, Close, Away }

    private var over = false
    private var on = false

    /** [titles]: how many there are to show, null while they aren't known. */
    fun look(positionMs: Long, durationMs: Long, ended: Boolean, titles: Int?): Step {
        val atStart = positionMs in 1 until 30_000 && !ended
        if (on) {
            if (atStart) { on = false; over = false; return Step.Away }
            return Step.None
        }
        if (atStart) over = false
        if (titles == null || durationMs < SHORTEST || over || !ended) return Step.None
        over = true
        if (titles == 0) return Step.Close
        on = true
        return Step.Show
    }

    /** Clips never get one. */
    companion object { const val SHORTEST = 90_000L }
}

/** "Still watching?" after so many episodes that followed one another with nobody at the controls. */
class Unattended(private val after: Int) {
    private var episodes = 0
    fun touched() { episodes = 0 }
    /** Whether the next one waits for an answer; it is counted where it doesn't. */
    fun asks(): Boolean {
        if (after > 0 && episodes + 1 >= after) return true
        episodes++
        return false
    }
}

/** How much is read ahead, by what Android lets the app have: a small phone would be ended for more. */
fun readAheadBytes(memoryClassMb: Int): Int = (memoryClassMb / 4).coerceIn(24, 128) * 1024 * 1024

/** "1:02:03", "2:03". */
fun clockText(ms: Long): String {
    val s = (ms / 1000).coerceAtLeast(0)
    return if (s >= 3600) "%d:%02d:%02d".format(java.util.Locale.ROOT, s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(java.util.Locale.ROOT, s / 60, s % 60)
}

/** "1.25×", "2×". */
fun speedText(s: Float): String = "%.2f".format(java.util.Locale.ROOT, s).trimEnd('0').trimEnd('.') + "×"

/** "+0.3 s", as the shift of subtitles and sound is written. */
fun delayText(ms: Long): String {
    val tenths = (ms / 100.0).roundToInt()
    return if (tenths == 0) "0 s" else (if (tenths > 0) "+" else "−") + "%.1f s".format(java.util.Locale.ROOT, abs(tenths) / 10.0)
}
