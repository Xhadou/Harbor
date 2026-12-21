package app.harbor.tv

import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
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
internal fun activeSegment(segments: List<SkipSegment>, positionMs: Long): SkipSegment? =
    segments.firstOrNull { positionMs >= it.startMs && positionMs < it.endMs - 750 }

/** Where segments come from, best first. Only the file's own titled chapters are sure to fit it. */
internal enum class SkipSource(val knowsLength: Boolean) {
    Chapters(true), AniSkip(true), SkipDb(true), TheIntroDb(false), IntroDbApp(false),
    /** Untitled chapters taken for themes by their place and length: the file's own times, but a guess. */
    ChapterShapes(true),
}

/** One source's answer: its segments, the kinds it found out of range for this file's length, or that it failed. */
internal data class SourceAnswer(
    val segments: List<SkipSegment> = emptyList(),
    val outOfRange: Set<SkipKind> = emptySet(),
    val failed: Boolean = false,
) {
    companion object { val Failed = SourceAnswer(failed = true) }
}

private const val AGREE_MS = 5_000L

/**
 * Whether two other sources agree on a different timing for this kind while none backs [s], as the
 * Mac's merge has it. The file's own titled chapters are never outvoted.
 */
private fun outvoted(source: SkipSource, s: SkipSegment, all: List<Pair<SkipSource, SkipSegment>>): Boolean {
    fun agree(a: Pair<SkipSource, SkipSegment>, b: Pair<SkipSource, SkipSegment>) = a.first != b.first &&
        a.second.kind == b.second.kind && a.second.preview == b.second.preview &&
        abs(a.second.startMs - b.second.startMs) <= AGREE_MS && abs(a.second.endMs - b.second.endMs) <= AGREE_MS
    val own = source to s
    if (source == SkipSource.Chapters || all.any { agree(own, it) }) return false
    return all.any { o -> o.first != source && o.second.kind == s.kind && o.second.preview == s.preview && all.any { agree(o, it) } }
}

/**
 * One segment per kind, from the best source that has a usable one; a lower source never adds a
 * second of a kind, nor one overlapping what a better source gave. A preview is kept apart from
 * the credits: one never takes the other's place. TheIntroDB and IntroDB.app can't check the
 * file's length, so a kind SkipDB finds out of range is left out of theirs. Nothing below a
 * source still [pending] is taken: a weaker answer skipped early would be skipped again when the
 * better one came with other times. A timing two others contradict together is passed over.
 */
internal fun mergeSources(answers: Map<SkipSource, SourceAnswer>, durationMs: Long, pending: Set<SkipSource> = emptySet()): List<SkipSegment> {
    val vetoed = if (durationMs > 0) answers[SkipSource.SkipDb]?.outOfRange.orEmpty() else emptySet()
    val usable = SkipSource.entries.associateWith { source ->
        usableSegments(answers[source]?.segments.orEmpty(), durationMs).filter { source.knowsLength || it.kind !in vetoed }
    }
    val all = usable.flatMap { (source, list) -> list.map { source to it } }
    val merged = mutableListOf<SkipSegment>()
    for (source in SkipSource.entries) {
        if (source in pending) break
        val taken = merged.map { it.kind to it.preview }.toSet()
        for (s in usable.getValue(source)) {
            if ((s.kind to s.preview) in taken || outvoted(source, s, all)) continue
            if (merged.any { s.startMs < it.endMs && s.endMs > it.startMs }) continue
            merged += s
        }
    }
    return merged.sortedBy { it.startMs }
}

private const val END_SLACK_MS = 5_000L

/** Credits that run to the end of the file, or within a few seconds of it. */
internal fun runsToEnd(s: SkipSegment, durationMs: Long) = s.kind == SkipKind.Outro && durationMs > 0 && s.endMs >= durationMs - END_SLACK_MS

/** Skipping credits goes on to the next episode only when nothing follows them; else it lands where they end. */
internal fun skipsToNext(s: SkipSegment, durationMs: Long, hasNext: Boolean) = hasNext && runsToEnd(s, durationMs)

/**
 * Within the video, 2 s to 6 min long, and credits only in its second half. Credits that run to
 * the end may be longer, but only from the last quarter on: an open-ended timing from another cut
 * stretched over a longer file would otherwise take a scene for credits.
 */
internal fun usableSegments(segments: List<SkipSegment>, durationMs: Long): List<SkipSegment> {
    if (durationMs <= 0) return segments
    return segments.filter { it.startMs < durationMs }
        .map { if (it.endMs > durationMs) it.copy(endMs = durationMs) else it }
        .filter { (it.endMs - it.startMs).let { len -> len >= 2_000L && (len <= 360_000L || (runsToEnd(it, durationMs) && it.startMs >= durationMs * 3 / 4)) } }
        .filter { it.kind != SkipKind.Outro || it.startMs >= durationMs / 2 }
}

/** What a skip is remembered by for the rest of the playback, whichever merge it came from. */
internal val SkipSegment.key get() = "${kind.name}:$startMs:$endMs"

/** The segments auto-skipped in this playback. */
internal class SkippedSegments {
    private val keys = mutableSetOf<String>()
    private val undone = mutableListOf<SkipSegment>()
    /** True the first time only, and never for one the viewer went back to. */
    fun first(s: SkipSegment) = s !in this && keys.add(s.key)
    operator fun contains(s: SkipSegment) = s.key in keys || undone.any { it.sameAs(s) }
    /** The viewer took the skip back: from now on the segment only offers its button, under any source's times. */
    fun undo(s: SkipSegment) { undone += s }

    private fun SkipSegment.sameAs(o: SkipSegment) =
        kind == o.kind && preview == o.preview && startMs < o.endMs && o.startMs < endMs
}

/** How long "Undo skip" stays. */
internal const val UNDO_SKIP_MS = 4_000L

/** A skip that can be taken back: what was jumped, and where the viewer was. */
internal data class SkipUndo(val segments: List<SkipSegment>, val backToMs: Long)

/**
 * The undo after skipping [s] from [fromMs]. A skip that runs straight into the next one (a recap,
 * then the intro) while the last could still be taken back is one jump to the viewer, so its undo
 * goes back to before both.
 */
internal fun undoAfter(s: SkipSegment, fromMs: Long, showing: SkipUndo?): SkipUndo =
    if (showing != null && fromMs - showing.segments.last().endMs in 0..CHAINED_MS) SkipUndo(showing.segments + s, showing.backToMs)
    else SkipUndo(listOf(s), fromMs)

/** A second skip this soon after the first landed is the same jump. */
private const val CHAINED_MS = 1_500L

/** The button shows unless the kind is skipped by itself; seeking back into a skipped one brings it. */
internal fun skipButtonWanted(s: SkipSegment, settings: SkipSettings, skipped: SkippedSegments) =
    settings.showButton && (!settings.auto(s.kind) || s in skipped)

/**
 * Asks every source at once and sends the merge again as each answers, so a recap at 0:00 needn't
 * wait for the slowest. Kept for the session only when no source failed: one that did is asked
 * again next time.
 */
internal fun lookUp(
    key: String,
    cache: MutableMap<String, List<SkipSegment>>,
    durationMs: Long,
    asks: CoroutineScope.() -> Map<SkipSource, suspend () -> SourceAnswer>,
): Flow<List<SkipSegment>> = channelFlow {
    cache[key]?.let { send(it); return@channelFlow }
    val sources = asks()
    val answers = mutableMapOf<SkipSource, SourceAnswer>()
    val lock = Mutex()
    coroutineScope {
        for ((source, ask) in sources) launch {
            val answer = try { ask() } catch (e: CancellationException) { throw e } catch (e: Exception) { SourceAnswer.Failed }
            lock.withLock {
                answers[source] = answer
                send(mergeSources(answers, durationMs, sources.keys - answers.keys))
            }
        }
    }
    if (answers.values.none { it.failed }) cache[key] = mergeSources(answers, durationMs)
}.distinctUntilChanged()

object SkipTimes {
    private val cache = ConcurrentHashMap<String, List<SkipSegment>>()
    private val kitsuToMal = ConcurrentHashMap<Long, Long>()

    /**
     * Every source at once, each answer as it comes; a failure only leaves its own part out. [titleId]
     * is the title's id, [videoId] the episode's ("tt1234:2:8", "kitsu:42:8"), [introDbKey] TheIntroDB's
     * optional key.
     */
    fun fetch(titleId: String, videoId: String, durationMs: Long, introDbKey: String?, url: String? = null): Flow<List<SkipSegment>> {
        val rest = videoId.removePrefix(titleId).removePrefix(":").split(':').mapNotNull { it.toLongOrNull() }
        val season = if (rest.size >= 2) rest[rest.size - 2] else null
        val episode = rest.lastOrNull()
        val sec = durationMs / 1000
        val imdb = titleId.takeIf { it.startsWith("tt") }
        val kitsu = titleId.takeIf { it.startsWith("kitsu:") }?.removePrefix("kitsu:")?.substringBefore(':')?.toLongOrNull()
        return lookUp("$videoId|$sec", cache, durationMs) {
            val chapters = async { Chapters.segments(url, durationMs) }
            buildMap<SkipSource, suspend () -> SourceAnswer> {
                put(SkipSource.Chapters) { chapters.await().titled }
                put(SkipSource.ChapterShapes) { chapters.await().shaped }
                if (kitsu != null && episode != null) put(SkipSource.AniSkip) { aniSkip(kitsu, episode, sec) }
                if (imdb != null) {
                    put(SkipSource.SkipDb) { skipDb(imdb, season, episode, sec) }
                    put(SkipSource.TheIntroDb) { theIntroDb(imdb, season, episode, durationMs, introDbKey) }
                    if (season != null && episode != null) put(SkipSource.IntroDbApp) { introDbApp(imdb, season, episode) }
                }
            }
        }
    }

    /**
     * The body, or null for a 404 (nothing known); any other failure throws, so it isn't kept as
     * "nothing". Leaving the player cancels the request, as Chapters.bytes does.
     */
    private suspend fun json(url: String, bearer: String? = null): JsonElement? {
        val req = Request.Builder().url(url).apply { if (!bearer.isNullOrBlank()) header("Authorization", "Bearer $bearer") }.build()
        val call = Net.client.newCall(req)
        // Lower sources wait on the answers above them, so no source may hang for Net's 35 s.
        call.timeout().timeout(8, TimeUnit.SECONDS)
        try {
            return suspendCancellableCoroutine { c ->
                c.invokeOnCancellation { call.cancel() }
                call.enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) = c.resumeWithException(e)
                    override fun onResponse(call: Call, response: Response) = c.resumeWith(runCatching {
                        response.use { r ->
                            when {
                                r.isSuccessful -> Parser.parseToJsonElement(r.body!!.string())
                                r.code == 404 -> null
                                else -> throw IOException("HTTP ${r.code}")
                            }
                        }
                    })
                })
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "skip times: ${url.substringBefore('?')} $e")
            throw e
        }
    }

    private fun num(o: JsonObject?, k: String): Double? = (o?.get(k) as? JsonPrimitive)?.doubleOrNull

    private fun match(raw: JsonElement?) = ((raw as? JsonObject)?.get("match") as? JsonPrimitive)?.contentOrNull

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
            segments = fields.mapNotNull { (field, kind) -> msSegment(s[field], kind, 0.35)?.copy(preview = field == "preview") },
            // A preview out of range says nothing about the credits.
            outOfRange = fields.filter { (field, _) -> field != "preview" && match(s[field]) == "out-of-range" }.map { it.second }.toSet(),
        )
    }

    private suspend fun skipDb(imdb: String, season: Long?, episode: Long?, sec: Long): SourceAnswer {
        val q = buildString {
            append("imdb_id=").append(imdb)
            if (season != null && episode != null) append("&season=").append(season).append("&episode=").append(episode)
            if (sec > 0) append("&duration=").append(sec)
        }
        return skipDbAnswer(json("https://api.skipdb.tv/api/segments?$q")).also {
            if (it.outOfRange.isNotEmpty()) android.util.Log.i("HarborTV", "skip times: SkipDB finds ${it.outOfRange} out of range for ${sec}s")
        }
    }

    private suspend fun introDbApp(imdb: String, season: Long, episode: Long): SourceAnswer {
        val o = json("https://api.introdb.app/segments?imdb_id=$imdb&season=$season&episode=$episode") as? JsonObject ?: return SourceAnswer()
        return SourceAnswer(listOfNotNull(msSegment(o["intro"], SkipKind.Intro), msSegment(o["recap"], SkipKind.Recap), msSegment(o["outro"], SkipKind.Outro)))
    }

    /** Lists of `{start_ms, end_ms}`; a missing start is the beginning and a missing end the video's end. */
    private suspend fun theIntroDb(imdb: String, season: Long?, episode: Long?, durationMs: Long, key: String?): SourceAnswer {
        val q = buildString {
            append("imdb_id=").append(imdb)
            if (season != null && episode != null) append("&season=").append(season).append("&episode=").append(episode)
            if (durationMs > 0) append("&duration_ms=").append(durationMs)
        }
        val o = json("https://api.theintrodb.org/v4/media?$q", key) as? JsonObject ?: return SourceAnswer()
        fun spans(field: String, kind: SkipKind) = (o[field] as? JsonArray).orEmpty().mapNotNull { e ->
            val s = e as? JsonObject ?: return@mapNotNull null
            val start = num(s, "start_ms") ?: 0.0
            val end = num(s, "end_ms") ?: durationMs.takeIf { it > 0 }?.toDouble() ?: return@mapNotNull null
            if (end > start) SkipSegment(kind, start.toLong(), end.toLong()) else null
        }
        return SourceAnswer(spans("intro", SkipKind.Intro) + spans("recap", SkipKind.Recap) + spans("credits", SkipKind.Outro) + spans("preview", SkipKind.Outro).map { it.copy(preview = true) })
    }

    private suspend fun aniSkip(kitsu: Long, episode: Long, sec: Long): SourceAnswer {
        val mal = kitsuToMal[kitsu] ?: run {
            val data = (json("https://kitsu.io/api/edge/anime/$kitsu/mappings") as? JsonObject)?.get("data") as? JsonArray
            val id = data?.firstNotNullOfOrNull { d ->
                val a = (d as? JsonObject)?.get("attributes") as? JsonObject
                if ((a?.get("externalSite") as? JsonPrimitive)?.contentOrNull == "myanimelist/anime") (a["externalId"] as? JsonPrimitive)?.contentOrNull?.toLongOrNull() else null
            } ?: return SourceAnswer()
            id.also { kitsuToMal[kitsu] = it }
        }
        val types = listOf("op", "ed", "mixed-op", "mixed-ed", "recap").joinToString("&") { "types=$it" }
        val o = json("https://api.aniskip.com/v2/skip-times/$mal/$episode?$types&episodeLength=$sec") as? JsonObject ?: return SourceAnswer()
        if ((o["found"] as? JsonPrimitive)?.booleanOrNull != true) return SourceAnswer()
        return SourceAnswer((o["results"] as? JsonArray).orEmpty().mapNotNull { r ->
            val ro = r as? JsonObject ?: return@mapNotNull null
            val iv = ro["interval"] as? JsonObject
            val start = num(iv, "startTime") ?: return@mapNotNull null
            val end = num(iv, "endTime") ?: return@mapNotNull null
            val kind = when ((ro["skipType"] as? JsonPrimitive)?.contentOrNull) { "ed", "mixed-ed" -> SkipKind.Outro; "recap" -> SkipKind.Recap; else -> SkipKind.Intro }
            if (end > start) SkipSegment(kind, (start * 1000).toLong(), (end * 1000).toLong()) else null
        }.sortedBy { it.startMs })
    }
}
