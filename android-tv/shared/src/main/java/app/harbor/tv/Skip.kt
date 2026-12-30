package app.harbor.tv

import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Request
import okhttp3.Response
import java.io.IOException
import kotlin.coroutines.resumeWithException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/*
 * Intros, recaps and credits to skip: the file's own titled chapters (Chapters.kt), then the
 * same public services the Mac asks (src/lib/skip-intro): AniSkip for Kitsu anime, SkipDB,
 * TheIntroDB and IntroDB.app by IMDb id. The Mac's ad source needs its own fingerprints,
 * which the TV doesn't have.
 */

enum class SkipKind(val label: String) { Intro("Skip intro"), Recap("Skip recap"), Outro("Skip credits") }

/** [preview] marks a next-episode preview after the credits: skipped like credits, but never standing in for them. */
data class SkipSegment(val kind: SkipKind, val startMs: Long, val endMs: Long, val preview: Boolean = false)

/** The profile's skip settings from its Mac (Settings › Player); the Mac's defaults otherwise. */
data class SkipSettings(
    val autoIntro: Boolean = false,
    val autoRecap: Boolean = false,
    val autoOutro: Boolean = false,
    val showButton: Boolean = true,
    /** Seconds the button stays; 0: for the whole segment. */
    val hideAfterSec: Int = 0,
) {
    /** Something is made of the times that are found. */
    val on: Boolean get() = showButton || autoIntro || autoRecap || autoOutro
    fun auto(kind: SkipKind) = when (kind) { SkipKind.Intro -> autoIntro; SkipKind.Recap -> autoRecap; SkipKind.Outro -> autoOutro }

    companion object {
        fun from(settings: JsonObject?): SkipSettings {
            if (settings == null) return SkipSettings()
            fun flag(k: String, d: Boolean) = (settings[k] as? JsonPrimitive)?.booleanOrNull ?: d
            return SkipSettings(
                autoIntro = flag("autoSkipIntro", false),
                autoRecap = flag("autoSkipRecap", false),
                autoOutro = flag("autoSkipOutro", false),
                showButton = flag("showSkipButton", true),
                hideAfterSec = (settings["skipButtonHideSec"] as? JsonPrimitive)?.doubleOrNull?.toInt()?.coerceAtLeast(0) ?: 0,
            )
        }
    }
}

/** The segment playing now; it ends a little early, as the Mac's does, so a skip never lands short. */
fun activeSegment(segments: List<SkipSegment>, positionMs: Long): SkipSegment? =
    segments.firstOrNull { positionMs >= it.startMs && positionMs < it.endMs - 750 }

/** The shortest rest of an opening or a recap still worth a skip. */
private const val WORTH_MS = 5_000L

/**
 * Whether a segment is worth offering, or skipping by itself, from here: not with only a moment of an opening
 * left, which would come and go before it is read. One already [offered] stays until the segment ends.
 */
fun worthSkipping(s: SkipSegment, positionMs: Long, offered: Boolean): Boolean =
    s.kind == SkipKind.Outro || offered || s.endMs - positionMs >= minOf(WORTH_MS, (s.endMs - s.startMs) / 2)

/**
 * New times beside those the viewer has already met: what was offered or skipped keeps its times for the rest of
 * the playback, so the button never jumps, and an opening just skipped isn't skipped again under other times.
 */
fun keeping(met: List<SkipSegment>, merged: List<SkipSegment>): List<SkipSegment> =
    if (met.isEmpty()) merged
    else (met + merged.filter { m -> met.none { it.sameKind(m) || it.overlaps(m) } }).sortedBy { it.startMs }

/** Where segments come from. Only the file's own titled chapters are sure to fit it. */
internal enum class SkipSource(
    val knowsLength: Boolean,
    /** What a claim of its weighs when the answer itself doesn't say. */
    val usual: Double,
    /** The most a claim of its can weigh: what may still come from one that hasn't answered. */
    val most: Double = usual,
) {
    Chapters(true, SkipWeight.TITLED),
    AniSkip(true, SkipWeight.ANI_SKIP),
    SkipDb(true, SkipWeight.SKIP_DB * 0.9, SkipWeight.SKIP_DB),
    TheIntroDb(false, SkipWeight.THE_INTRO_DB),
    IntroDbApp(false, SkipWeight.INTRO_DB_APP, SkipWeight.INTRO_DB_APP_TWICE),
    /** Untitled chapters taken for themes by their place and length: the file's own times, but a guess. */
    ChapterShapes(true, SkipWeight.SHAPE, SkipWeight.THEME_SHAPE),
}

/**
 * How far a claim is trusted, set by the services' answers for some 300 episodes: any two of them that agree
 * outweigh one that stands alone, however good.
 */
internal object SkipWeight {
    /** The file's own word: nothing outweighs it. */
    const val TITLED = 100.0
    const val ANI_SKIP = 0.75
    /** SkipDB, times its own confidence; the second when it doesn't know what length its times are for. */
    const val SKIP_DB = 0.8
    const val SKIP_DB_AGNOSTIC = 0.6
    /** These never see the file's length. IntroDB.app tells how many sent the same. */
    const val THE_INTRO_DB = 0.4
    const val INTRO_DB_APP = 0.37
    const val INTRO_DB_APP_TWICE = 0.5
    /** Untitled chapters: one as long as a theme likely is it, any other is a guess. */
    const val SHAPE = 0.3
    const val THEME_SHAPE = 0.5
    /** Less than this is better not shown than wrong. */
    const val LEAST = 0.25
    /** A service that knows the times to be for this very length. */
    const val SURE = 0.6

    private const val ANI_SKIP_FAR = 0.15
    /** Two copies of one release differ by no more. */
    const val SAME_LENGTH_MS = 3_000L

    /** AniSkip, by how far the length its times were sent in for is from the file's: whole up to 3 s, next to nothing from 10 s on. */
    fun aniSkip(offMs: Long?): Double =
        if (offMs == null) ANI_SKIP_FAR
        else maxOf(ANI_SKIP_FAR, ANI_SKIP - (ANI_SKIP - ANI_SKIP_FAR) * maxOf(0.0, (offMs - SAME_LENGTH_MS) / 7_000.0))

    /** An anime's opening and ending run a minute and a half. */
    fun chapter(s: SkipSegment): Double = if (s.endMs - s.startMs in 80_000L..100_000L) THEME_SHAPE else SHAPE
}

/** What a source says of one segment, and how far that is trusted; null: as the source usually is. */
internal data class SkipClaim(
    val segment: SkipSegment,
    val weight: Double? = null,
    /** The file's length was held against the one the times were taken from. */
    val checked: Boolean? = null,
)

/** One source's answer: its segments, the kinds it found out of range for this file's length, or that it failed. */
internal data class SourceAnswer(
    val claims: List<SkipClaim>,
    val outOfRange: Set<SkipKind> = emptySet(),
    /** Times known to be another release's, whose length is far from this file's. */
    val elsewhere: List<SkipSegment> = emptyList(),
    val failed: Boolean = false,
) {
    val segments: List<SkipSegment> get() = claims.map { it.segment }

    companion object { val Failed = SourceAnswer(failed = true) }
}

internal fun SourceAnswer(segments: List<SkipSegment> = emptyList(), outOfRange: Set<SkipKind> = emptySet(), failed: Boolean = false) =
    SourceAnswer(claims = segments.map { SkipClaim(it) }, outOfRange = outOfRange, failed = failed)

private const val AGREE_MS = 5_000L
/** Where credits begin is a matter of taste: over the last scene, or once it is dark. */
private const val CREDITS_AGREE_MS = 15_000L

private fun SkipSegment.sameKind(o: SkipSegment) = kind == o.kind && preview == o.preview
private fun SkipSegment.overlaps(o: SkipSegment) = startMs < o.endMs && o.startMs < endMs
private fun SkipSegment.agrees(o: SkipSegment, begins: Long = AGREE_MS) =
    sameKind(o) && abs(startMs - o.startMs) <= begins && abs(endMs - o.endMs) <= AGREE_MS
/** Close enough to count for one another. */
private fun SkipSegment.backs(o: SkipSegment) = agrees(o, if (kind == SkipKind.Outro && !preview) CREDITS_AGREE_MS else AGREE_MS)

private class Claim(val source: SkipSource, val segment: SkipSegment, val weight: Double, val checked: Boolean)

// One source, two intros: the longer is the opening, not a card before it.
private val stronger = compareBy<Claim>({ -it.weight }, { it.source.ordinal }, { it.segment.startMs - it.segment.endMs })

/** Claims of different sources that agree on one timing: they add up, and the strongest gives the times. */
private class Agreement(centre: Claim, all: List<Claim>) {
    /** Each source backs it once, with its strongest claim. */
    val members: List<Claim> = all.filter { it.segment.backs(centre.segment) }.sortedWith(stronger).distinctBy { it.source }
    val best: Claim get() = members[0]
    val segment: SkipSegment get() = best.segment
    val weight: Double = members.sumOf { it.weight }
}

/**
 * One segment per kind: the timing with the most weight behind it, unless that is too little to
 * trust, or it overlaps a weightier one of another kind. A preview is kept apart from the credits:
 * one never takes the other's place. Times never held against the file's length (TheIntroDB's,
 * IntroDB.app's, some of SkipDB's) are left out for a kind SkipDB finds out of range, and where they
 * are the ones AniSkip has for another release or run into a segment that is sure. While sources are
 * [pending], only what they could no longer change is given: a weaker answer skipped early would be
 * skipped again when the better one came with other times.
 */
internal fun mergeSources(answers: Map<SkipSource, SourceAnswer>, durationMs: Long, pending: Set<SkipSource> = emptySet()): List<SkipSegment> {
    val vetoed = if (durationMs > 0) answers[SkipSource.SkipDb]?.outOfRange.orEmpty() else emptySet()
    val claimed = SkipSource.entries.flatMap { source ->
        answers[source]?.claims.orEmpty().mapNotNull { c ->
            val s = usable(c.segment, durationMs) ?: return@mapNotNull null
            val usual = if (source == SkipSource.ChapterShapes) SkipWeight.chapter(s) else source.usual
            Claim(source, s, c.weight ?: usual, c.checked ?: source.knowsLength)
        }
    }
    val elsewhere = answers[SkipSource.AniSkip]?.elsewhere.orEmpty().filter { e -> claimed.none { it.checked && it.segment.agrees(e) } }
    fun isElsewhere(c: Claim) = elsewhere.any { c.segment.agrees(it) }
    val own = claimed.filter { it.source == SkipSource.AniSkip }
    // One that tells another release's times for one kind, and this one's for none, tells them for all.
    val foreign = claimed.filter { !it.checked && isElsewhere(it) }.map { it.source }.toSet()
        .filter { s -> claimed.none { c -> c.source == s && own.any { it.segment.agrees(c.segment) } } }
    // What stands for certain in this file: an opening can't begin in the middle of its recap.
    val sure = claimed.filter { it.checked && it.weight >= SkipWeight.SURE }.map { it.segment }
    val all = claimed.filter { c ->
        if (c.checked) return@filter true
        if (c.segment.kind in vetoed || c.source in foreign || isElsewhere(c)) return@filter false
        sure.none { it.kind != c.segment.kind && minOf(it.endMs, c.segment.endMs) - maxOf(it.startMs, c.segment.startMs) > AGREE_MS }
    }
    val agreements = all.map { Agreement(it, all) }
        // The credits come before a preview they run into.
        .sortedWith(compareBy<Agreement> { it.segment.preview }.thenByDescending { it.weight }.then { a, b -> stronger.compare(a.best, b.best) })

    /** Nothing the pending ones may say, even all together, makes another timing the weightier. */
    fun settled(a: Agreement): Boolean {
        if (pending.isEmpty()) return true
        if (SkipSource.Chapters in pending) return false
        // These two may still strike out what was never held against the length.
        val struck = SkipSource.SkipDb in pending || SkipSource.AniSkip in pending
        val kept = a.members.filter { it.checked || !struck }.sumOf { it.weight }
        val rival = agreements.firstOrNull { if (it.segment.sameKind(a.segment)) !it.segment.backs(a.segment) else it.segment.overlaps(a.segment) && !it.segment.preview }
        return kept > (rival?.weight ?: 0.0) + pending.sumOf { it.most }
    }

    val merged = mutableListOf<SkipSegment>()
    val decided = mutableSetOf<Pair<SkipKind, Boolean>>()
    for (a in agreements) {
        if (a.weight < SkipWeight.LEAST || !decided.add(a.segment.kind to a.segment.preview) || !settled(a)) continue
        var s = a.segment
        // A recap runs into the intro: times are rounded, so they may cross by a moment.
        for (m in merged) if (m.kind != s.kind && m.overlaps(s)) {
            if (m.endMs - s.startMs in 0..1_000) s = s.copy(startMs = m.endMs)
            else if (s.endMs - m.startMs in 0..1_000) s = s.copy(endMs = m.startMs)
        }
        if (s.endMs > s.startMs && merged.none { it.overlaps(s) }) merged += s
    }
    return merged.sortedBy { it.startMs }
}

private const val END_SLACK_MS = 5_000L

/** Credits that run to the end of the file, or within a few seconds of it. */
internal fun runsToEnd(s: SkipSegment, durationMs: Long) = s.kind == SkipKind.Outro && durationMs > 0 && s.endMs >= durationMs - END_SLACK_MS

/** Skipping credits goes on to the next episode only when nothing follows them; else it lands where they end. */
fun skipsToNext(s: SkipSegment, durationMs: Long, hasNext: Boolean) = hasNext && runsToEnd(s, durationMs)

/**
 * Within the video, 2 s to 6 min long, and where its kind belongs: an intro starts in the first half, a recap
 * in the first quarter, credits in the last third. Services mix the names up, so what stands elsewhere is
 * dropped, not taken for the other kind. Credits that run to the end may be longer, but only from the last
 * quarter on: an open-ended timing from another cut stretched over a longer file would otherwise take a scene
 * for credits.
 */
internal fun usableSegments(segments: List<SkipSegment>, durationMs: Long): List<SkipSegment> = segments.mapNotNull { usable(it, durationMs) }

private fun usable(segment: SkipSegment, durationMs: Long): SkipSegment? {
    if (durationMs <= 0) return segment
    val s = segment.copy(endMs = minOf(segment.endMs, durationMs))
    val len = s.endMs - s.startMs
    if (len < 2_000 || (len > 360_000 && !(runsToEnd(s, durationMs) && s.startMs >= durationMs * 3 / 4))) return null
    val belongs = when (s.kind) {
        SkipKind.Intro -> s.startMs < durationMs / 2
        SkipKind.Recap -> s.startMs < durationMs / 4
        SkipKind.Outro -> s.startMs >= durationMs * 2 / 3
    }
    return s.takeIf { belongs }
}

/** What a skip is remembered by for the rest of the playback, whichever merge it came from. */
internal val SkipSegment.key get() = "${kind.name}:$startMs:$endMs"

/** The segments auto-skipped in this playback. */
class SkippedSegments {
    private val keys = mutableSetOf<String>()
    private val undone = mutableListOf<SkipSegment>()
    /** True the first time only, and never for one the viewer went back to. */
    fun first(s: SkipSegment) = s !in this && keys.add(s.key)
    operator fun contains(s: SkipSegment) = s.key in keys || undone.any { it.sameAs(s) }
    /** The viewer took the skip back: from now on the segment only offers its button, under any source's times. */
    fun undo(s: SkipSegment) { undone += s }

    private fun SkipSegment.sameAs(o: SkipSegment) = sameKind(o) && overlaps(o)
}

/** How long "Undo skip" stays. */
const val UNDO_SKIP_MS = 4_000L

/** A skip that can be taken back: what was jumped, and where the viewer was. */
data class SkipUndo(val segments: List<SkipSegment>, val backToMs: Long)

/**
 * The undo after skipping [s] from [fromMs]. A skip that runs straight into the next one (a recap,
 * then the intro) while the last could still be taken back is one jump to the viewer, so its undo
 * goes back to before both.
 */
fun undoAfter(s: SkipSegment, fromMs: Long, showing: SkipUndo?): SkipUndo =
    if (showing != null && fromMs - showing.segments.last().endMs in 0..CHAINED_MS) SkipUndo(showing.segments + s, showing.backToMs)
    else SkipUndo(listOf(s), fromMs)

/** A second skip this soon after the first landed is the same jump. */
private const val CHAINED_MS = 1_500L

/** The button shows unless the kind is skipped by itself; seeking back into a skipped one brings it. */
fun skipButtonWanted(s: SkipSegment, settings: SkipSettings, skipped: SkippedSegments) =
    settings.showButton && (!settings.auto(s.kind) || s in skipped)

/**
 * Asks every source at once and sends the merge again as each answers, so a recap at 0:00 needn't
 * wait for the slowest. Kept for the session only when no source failed: one that did is asked
 * again next time. One that hangs holds the rest back no longer than [patienceMs]; its answer
 * still counts when it comes.
 */
internal fun lookUp(
    key: String,
    cache: MutableMap<String, List<SkipSegment>>,
    durationMs: Long,
    patienceMs: Long = 8_000,
    asks: CoroutineScope.() -> Map<SkipSource, suspend () -> SourceAnswer>,
): Flow<List<SkipSegment>> = channelFlow {
    cache[key]?.let { send(it); return@channelFlow }
    val answers = mutableMapOf<SkipSource, SourceAnswer>()
    var late = false
    val lock = Mutex()
    coroutineScope {
        val sources = asks()
        suspend fun merged() = send(mergeSources(answers, durationMs, if (late) emptySet() else sources.keys - answers.keys))
        val patience = if (sources.isEmpty()) null else launch {
            delay(patienceMs)
            lock.withLock { late = true; merged() }
        }
        val asking = sources.map { (source, ask) ->
            launch {
                val answer = try { ask() } catch (e: CancellationException) { throw e } catch (e: Exception) { SourceAnswer.Failed }
                lock.withLock { answers[source] = answer; merged() }
            }
        }
        asking.joinAll()
        patience?.cancel()
    }
    if (answers.values.none { it.failed }) cache[key] = mergeSources(answers, durationMs)
}.distinctUntilChanged()

/** What the services send, and what to ask them. */
object SkipTimes {
    private val cache = ConcurrentHashMap<String, List<SkipSegment>>()
    private val services = SkipServices(::overHttp)

    /**
     * Every source at once, each answer as it comes; a failure only leaves its own part out. [titleId]
     * is the title's id, [videoId] the episode's ("tt1234:2:8", "kitsu:42:8"), [introDbKey] TheIntroDB's
     * optional key. [place] and [entry]: how IMDb and Kitsu know the same episode, where that was
     * looked up; else only what the ids themselves say.
     */
    fun fetch(
        titleId: String, videoId: String, durationMs: Long, introDbKey: String?, url: String? = null,
        place: SkipPlace? = SkipPlace.of(titleId, seasonEpisode(titleId, videoId), aired = null, imdb = null),
        entry: SkipEntry? = SkipEntry.of(videoId),
    ): Flow<List<SkipSegment>> = lookUp(cacheKey(videoId, durationMs), cache, durationMs) {
        val chapters = async { Chapters.segments(url, durationMs) }
        buildMap {
            put(SkipSource.Chapters) { chapters.await().titled }
            put(SkipSource.ChapterShapes) { chapters.await().shaped }
            if (entry != null) put(SkipSource.AniSkip) { services.aniSkip(entry, durationMs) }
            if (place != null) {
                if (place.imdb != null) put(SkipSource.SkipDb) { services.skipDb(place, durationMs) }
                put(SkipSource.TheIntroDb) { services.theIntroDb(place, durationMs, introDbKey) }
                if (place.imdb != null && place.season != null) put(SkipSource.IntroDbApp) { services.introDbApp(place) }
            }
        }
    }

    /** [fetch], where [known] still has to be looked up: what needs nothing of it doesn't wait. */
    fun fetch(videoId: String, durationMs: Long, introDbKey: String?, url: String?, known: suspend () -> SkipKnown): Flow<List<SkipSegment>> =
        lookUp(cacheKey(videoId, durationMs) + "|known", cache, durationMs) {
            val chapters = async { Chapters.segments(url, durationMs) }
            val found = async { try { known() } catch (e: CancellationException) { throw e } catch (e: Exception) { null } }
            // A failure only keeps the merge from being kept: the next opening looks again.
            fun ask(what: suspend (SkipKnown) -> SourceAnswer?): suspend () -> SourceAnswer =
                { found.await().let { k -> k?.let { what(it) } ?: if (k?.whole == true) SourceAnswer() else SourceAnswer.Failed } }
            mapOf(
                SkipSource.Chapters to suspend { chapters.await().titled },
                SkipSource.ChapterShapes to suspend { chapters.await().shaped },
                SkipSource.AniSkip to ask { k -> k.entry?.let { services.aniSkip(it, durationMs) } },
                SkipSource.SkipDb to ask { k -> k.place?.let { services.skipDb(it, durationMs) } },
                SkipSource.TheIntroDb to ask { k -> k.place?.let { services.theIntroDb(it, durationMs, introDbKey) } },
                SkipSource.IntroDbApp to ask { k -> k.place?.let { services.introDbApp(it) } },
            )
        }

    /** What a cached merge is kept under: the video and the file's length in whole seconds. */
    internal fun cacheKey(videoId: String, durationMs: Long) = "$videoId|${durationMs / 1000}"

    private fun num(o: JsonObject?, k: String): Double? = (o?.get(k) as? JsonPrimitive)?.doubleOrNull
    private fun text(o: JsonObject?, k: String): String? = (o?.get(k) as? JsonPrimitive)?.contentOrNull
    private fun match(raw: JsonElement?) = text(raw as? JsonObject, "match")

    /** `{start_ms, end_ms}`: SkipDB and IntroDB.app. */
    private fun msSegment(raw: JsonElement?, kind: SkipKind, minConfidence: Double = 0.0): SkipSegment? {
        val o = raw as? JsonObject ?: return null
        if (match(o) == "out-of-range") return null
        num(o, "confidence")?.let { if (it < minConfidence) return null }
        // SkipDB moves a segment by the whole length difference, as if the file were cut at its start;
        // most differ at the end, so its own shift is undone.
        val shift = if ((o["adjusted"] as? JsonPrimitive)?.booleanOrNull == true) num(o, "offset_ms") ?: 0.0 else 0.0
        val start = (num(o, "start_ms") ?: return null) - shift
        val end = (num(o, "end_ms") ?: return null) - shift
        return if (end > start) SkipSegment(kind, start.toLong(), end.toLong()) else null
    }

    /** SkipDB's timings, its own shift undone, and the kinds whose length it found out of range. */
    internal fun skipDbAnswer(body: JsonElement?): SourceAnswer {
        val s = (body as? JsonObject)?.get("segments") as? JsonObject ?: return SourceAnswer()
        val fields = listOf("intro" to SkipKind.Intro, "recap" to SkipKind.Recap, "outro" to SkipKind.Outro, "preview" to SkipKind.Outro)
        return SourceAnswer(
            claims = fields.mapNotNull { (field, kind) ->
                val seg = msSegment(s[field], kind, 0.35)?.copy(preview = field == "preview") ?: return@mapNotNull null
                // "agnostic": it doesn't know what length the times are for.
                val checked = match(s[field]) in setOf("exact", "shifted")
                val base = if (checked) SkipWeight.SKIP_DB else SkipWeight.SKIP_DB_AGNOSTIC
                SkipClaim(seg, base * minOf(1.0, num(s[field] as? JsonObject, "confidence") ?: 1.0), checked)
            },
            // A preview out of range says nothing about the credits.
            outOfRange = fields.filter { (field, _) -> field != "preview" && match(s[field]) == "out-of-range" }.map { it.second }.toSet(),
        )
    }

    internal fun introDbAppAnswer(body: JsonElement?): SourceAnswer {
        val o = body as? JsonObject ?: return SourceAnswer()
        return SourceAnswer(claims = listOf("intro" to SkipKind.Intro, "recap" to SkipKind.Recap, "outro" to SkipKind.Outro).mapNotNull { (field, kind) ->
            val sent = num(o[field] as? JsonObject, "submission_count") ?: 1.0
            msSegment(o[field], kind)?.let { SkipClaim(it, if (sent > 1) SkipWeight.INTRO_DB_APP_TWICE else SkipWeight.INTRO_DB_APP) }
        })
    }

    /** Lists of `{start_ms, end_ms}`; a missing start is the beginning and a missing end the video's end. */
    internal fun theIntroDbAnswer(body: JsonElement?, durationMs: Long): SourceAnswer {
        val o = body as? JsonObject ?: return SourceAnswer()
        fun spans(field: String, kind: SkipKind) = (o[field] as? JsonArray).orEmpty().mapNotNull { e ->
            val s = e as? JsonObject ?: return@mapNotNull null
            val start = num(s, "start_ms") ?: 0.0
            val end = num(s, "end_ms") ?: durationMs.takeIf { it > 0 }?.toDouble() ?: return@mapNotNull null
            if (end > start) SkipSegment(kind, start.toLong(), end.toLong()) else null
        }
        return SourceAnswer(spans("intro", SkipKind.Intro) + spans("recap", SkipKind.Recap) + spans("credits", SkipKind.Outro) + spans("preview", SkipKind.Outro).map { it.copy(preview = true) })
    }

    /** The MyAnimeList id in Kitsu's mappings of an anime. */
    internal fun malId(inKitsuMappings: JsonElement?): Long? =
        ((inKitsuMappings as? JsonObject)?.get("data") as? JsonArray).orEmpty().firstNotNullOfOrNull { d ->
            val a = (d as? JsonObject)?.get("attributes") as? JsonObject
            if (text(a, "externalSite") == "myanimelist/anime") text(a, "externalId")?.toLongOrNull() else null
        }

    private class AniTime(val segment: SkipSegment, val lengthMs: Long?)

    /**
     * AniSkip's skip times for one episode. It gives times sent in for a length within about 20 s of the one
     * asked for, and another release of the same episode is often no further off: the nearer, the more they weigh.
     * [any]: what it says asked without a length. Its times for one further off than that are another release's.
     */
    internal fun aniSkipAnswer(body: JsonElement?, any: JsonElement? = null, durationMs: Long): SourceAnswer = SourceAnswer(
        claims = aniSkipTimes(body).map { t -> SkipClaim(t.segment, SkipWeight.aniSkip(t.lengthMs?.let { abs(it - durationMs) })) },
        elsewhere = aniSkipTimes(any).filter { t -> t.lengthMs != null && abs(t.lengthMs - durationMs) > ANI_SKIP_REACH_MS }.map { it.segment },
    )

    private fun aniSkipTimes(body: JsonElement?): List<AniTime> {
        val o = body as? JsonObject ?: return emptyList()
        if ((o["found"] as? JsonPrimitive)?.booleanOrNull != true) return emptyList()
        return (o["results"] as? JsonArray).orEmpty().mapNotNull { r ->
            val ro = r as? JsonObject ?: return@mapNotNull null
            val iv = ro["interval"] as? JsonObject
            val start = num(iv, "startTime") ?: return@mapNotNull null
            val end = num(iv, "endTime") ?: return@mapNotNull null
            if (end <= start) return@mapNotNull null
            val kind = when (text(ro, "skipType")) { "ed", "mixed-ed" -> SkipKind.Outro; "recap" -> SkipKind.Recap; else -> SkipKind.Intro }
            AniTime(SkipSegment(kind, (start * 1000).toLong(), (end * 1000).toLong()), num(ro, "episodeLength")?.let { (it * 1000).toLong() })
        }.sortedBy { it.segment.startMs }
    }

    private const val ANI_SKIP_REACH_MS = 20_000L

    /** Whether all its times were sent in for a file of this length; else it may have better ones for it. */
    internal fun aniSkipFits(body: JsonElement?, durationMs: Long): Boolean =
        aniSkipTimes(body).all { it.lengthMs != null && abs(it.lengthMs - durationMs) <= SkipWeight.SAME_LENGTH_MS }

    // ------------------------------------------------------------ requests

    internal fun skipDbUrl(imdb: String, season: Int?, episode: Int?, durationSec: Long): String {
        val at = if (season != null && episode != null) "&season=$season&episode=$episode" else ""
        return "https://api.skipdb.tv/api/segments?imdb_id=$imdb$at" + if (durationSec > 0) "&duration=$durationSec" else ""
    }

    internal fun introDbAppUrl(imdb: String, season: Int, episode: Int) = "https://api.introdb.app/segments?imdb_id=$imdb&season=$season&episode=$episode"

    /** Without the length: the answer is the same, and what was asked before it was known serves then. */
    internal fun theIntroDbUrl(p: SkipPlace): String {
        val at = if (p.season != null && p.episode != null) "&season=${p.season}&episode=${p.episode}" else ""
        return "https://api.theintrodb.org/v4/media?${p.tmdb?.let { "tmdb_id=$it" } ?: "imdb_id=${p.imdb.orEmpty()}"}$at"
    }

    internal fun kitsuMappingsUrl(kitsu: Long) = "https://kitsu.io/api/edge/anime/$kitsu/mappings"

    internal fun aniSkipUrl(mal: Long, episode: Int, durationSec: Long): String {
        val types = listOf("op", "ed", "mixed-op", "mixed-ed", "recap").joinToString("&") { "types=$it" }
        return "https://api.aniskip.com/v2/skip-times/$mal/$episode?$types&episodeLength=$durationSec"
    }

    /** Leaving the player cancels the request, as Chapters.bytes does. */
    private suspend fun overHttp(url: String, bearer: String?): SkipReply {
        val req = Request.Builder().url(url).apply { if (!bearer.isNullOrBlank()) header("Authorization", "Bearer $bearer") }.build()
        val call = Net.client.newCall(req)
        call.timeout().timeout(8, TimeUnit.SECONDS)
        try {
            return suspendCancellableCoroutine { c ->
                c.invokeOnCancellation { call.cancel() }
                call.enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) = c.resumeWithException(e)
                    override fun onResponse(call: Call, response: Response) = c.resumeWith(runCatching {
                        response.use { r ->
                            if (!r.isSuccessful) android.util.Log.w("HarborTV", "skip times: ${url.substringBefore('?')} HTTP ${r.code}")
                            SkipReply(r.code, if (r.isSuccessful) Parser.parseToJsonElement(r.body!!.string()) else null, r.header("Retry-After")?.toLongOrNull())
                        }
                    })
                })
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "skip times: ${url.substringBefore('?')} ${e.javaClass.simpleName}")
            throw e
        }
    }
}
