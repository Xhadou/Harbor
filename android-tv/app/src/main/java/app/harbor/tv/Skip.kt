package app.harbor.tv

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import okhttp3.Request
import java.util.concurrent.ConcurrentHashMap

/*
 * Intros, recaps and credits to skip, from the same public services the Mac asks
 * (src/lib/skip-intro): AniSkip for Kitsu anime, SkipDB, TheIntroDB and IntroDB.app by IMDb id,
 * then the file's own chapters (Chapters.kt). The Mac's ad source needs its own fingerprints,
 * which the TV doesn't have.
 */

enum class SkipKind(val label: String) { Intro("Skip intro"), Recap("Skip recap"), Outro("Skip credits") }

data class SkipSegment(val kind: SkipKind, val startMs: Long, val endMs: Long)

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

/** Earlier lists win where segments overlap (mergeSegments on the Mac). */
internal fun mergeSegments(lists: List<List<SkipSegment>>): List<SkipSegment> {
    val merged = mutableListOf<SkipSegment>()
    for (list in lists) for (s in list) if (merged.none { s.startMs < it.endMs && s.endMs > it.startMs }) merged += s
    return merged.sortedBy { it.startMs }
}

/** Within the video, 2 s to 6 min long, and credits only in its second half. */
internal fun usableSegments(segments: List<SkipSegment>, durationMs: Long): List<SkipSegment> {
    if (durationMs <= 0) return segments
    return segments.filter { it.startMs < durationMs }
        .map { if (it.endMs > durationMs) it.copy(endMs = durationMs) else it }
        .filter { (it.endMs - it.startMs) in 2_000L..360_000L }
        .filter { it.kind != SkipKind.Outro || it.startMs >= durationMs / 2 }
}

object SkipTimes {
    private val cache = ConcurrentHashMap<String, List<SkipSegment>>()
    private val kitsuToMal = ConcurrentHashMap<Long, Long>()

    /**
     * Every source at once; each failure only leaves its own part out. [titleId] is the title's id,
     * [videoId] the episode's ("tt1234:2:8", "kitsu:42:8"), [introDbKey] TheIntroDB's optional key.
     */
    suspend fun fetch(titleId: String, videoId: String, durationMs: Long, introDbKey: String?, url: String? = null): List<SkipSegment> {
        val key = "$videoId|${durationMs / 1000}"
        cache[key]?.let { return it }
        val rest = videoId.removePrefix(titleId).removePrefix(":").split(':').mapNotNull { it.toLongOrNull() }
        val season = if (rest.size >= 2) rest[rest.size - 2] else null
        val episode = rest.lastOrNull()
        val sec = durationMs / 1000
        val imdb = titleId.takeIf { it.startsWith("tt") }
        val kitsu = titleId.takeIf { it.startsWith("kitsu:") }?.removePrefix("kitsu:")?.substringBefore(':')?.toLongOrNull()
        val merged = coroutineScope {
            val ani = async { if (kitsu != null && episode != null) aniSkip(kitsu, episode, sec) else emptyList() }
            val skipDb = async { if (imdb != null) skipDb(imdb, season, episode, sec) else emptyList() }
            val introDb = async { if (imdb != null) theIntroDb(imdb, season, episode, durationMs, introDbKey) else emptyList() }
            val introApp = async { if (imdb != null && season != null && episode != null) introDbApp(imdb, season, episode) else emptyList() }
            val chapters = async { Chapters.segments(url, durationMs) }
            // The services first, the file's own chapters last, in the Mac's order.
            mergeSegments(listOf(ani.await(), skipDb.await(), introDb.await(), introApp.await(), chapters.await()))
        }
        return usableSegments(merged, durationMs).also { cache[key] = it }
    }

    private suspend fun json(url: String, bearer: String? = null): JsonElement? = withContext(Dispatchers.IO) {
        runCatching {
            val req = Request.Builder().url(url).apply { if (!bearer.isNullOrBlank()) header("Authorization", "Bearer $bearer") }.build()
            Net.client.newCall(req).execute().use { r -> if (r.isSuccessful) Parser.parseToJsonElement(r.body!!.string()) else null }
        }.onFailure { android.util.Log.w("HarborTV", "skip times: ${url.substringBefore('?')} $it") }.getOrNull()
    }

    private fun num(o: JsonObject?, k: String): Double? = (o?.get(k) as? JsonPrimitive)?.doubleOrNull

    /** `{start_ms, end_ms}`: SkipDB and IntroDB.app. */
    private fun msSegment(raw: JsonElement?, kind: SkipKind, minConfidence: Double = 0.0): SkipSegment? {
        val o = raw as? JsonObject ?: return null
        if ((o["match"] as? JsonPrimitive)?.contentOrNull == "out-of-range") return null
        num(o, "confidence")?.let { if (it < minConfidence) return null }
        val start = num(o, "start_ms") ?: return null
        val end = num(o, "end_ms") ?: return null
        return if (end > start) SkipSegment(kind, start.toLong(), end.toLong()) else null
    }

    private suspend fun skipDb(imdb: String, season: Long?, episode: Long?, sec: Long): List<SkipSegment> {
        val q = buildString {
            append("imdb_id=").append(imdb)
            if (season != null && episode != null) append("&season=").append(season).append("&episode=").append(episode)
            if (sec > 0) append("&duration=").append(sec)
        }
        val s = (json("https://api.skipdb.tv/api/segments?$q") as? JsonObject)?.get("segments") as? JsonObject ?: return emptyList()
        return listOfNotNull(
            msSegment(s["intro"], SkipKind.Intro, 0.35), msSegment(s["recap"], SkipKind.Recap, 0.35),
            msSegment(s["outro"], SkipKind.Outro, 0.35), msSegment(s["preview"], SkipKind.Outro, 0.35),
        )
    }

    private suspend fun introDbApp(imdb: String, season: Long, episode: Long): List<SkipSegment> {
        val o = json("https://api.introdb.app/segments?imdb_id=$imdb&season=$season&episode=$episode") as? JsonObject ?: return emptyList()
        return listOfNotNull(msSegment(o["intro"], SkipKind.Intro), msSegment(o["recap"], SkipKind.Recap), msSegment(o["outro"], SkipKind.Outro))
    }

    /** Lists of `{start_ms, end_ms}`; a missing start is the beginning and a missing end the video's end. */
    private suspend fun theIntroDb(imdb: String, season: Long?, episode: Long?, durationMs: Long, key: String?): List<SkipSegment> {
        val q = buildString {
            append("imdb_id=").append(imdb)
            if (season != null && episode != null) append("&season=").append(season).append("&episode=").append(episode)
            if (durationMs > 0) append("&duration_ms=").append(durationMs)
        }
        val o = json("https://api.theintrodb.org/v4/media?$q", key) as? JsonObject ?: return emptyList()
        fun spans(field: String, kind: SkipKind) = (o[field] as? JsonArray).orEmpty().mapNotNull { e ->
            val s = e as? JsonObject ?: return@mapNotNull null
            val start = num(s, "start_ms") ?: 0.0
            val end = num(s, "end_ms") ?: durationMs.takeIf { it > 0 }?.toDouble() ?: return@mapNotNull null
            if (end > start) SkipSegment(kind, start.toLong(), end.toLong()) else null
        }
        return spans("intro", SkipKind.Intro) + spans("recap", SkipKind.Recap) + spans("credits", SkipKind.Outro) + spans("preview", SkipKind.Outro)
    }

    private suspend fun aniSkip(kitsu: Long, episode: Long, sec: Long): List<SkipSegment> {
        val mal = kitsuToMal[kitsu] ?: run {
            val data = (json("https://kitsu.io/api/edge/anime/$kitsu/mappings") as? JsonObject)?.get("data") as? JsonArray
            val id = data?.firstNotNullOfOrNull { d ->
                val a = (d as? JsonObject)?.get("attributes") as? JsonObject
                if ((a?.get("externalSite") as? JsonPrimitive)?.contentOrNull == "myanimelist/anime") (a["externalId"] as? JsonPrimitive)?.contentOrNull?.toLongOrNull() else null
            } ?: return emptyList()
            id.also { kitsuToMal[kitsu] = it }
        }
        val types = listOf("op", "ed", "mixed-op", "mixed-ed", "recap").joinToString("&") { "types=$it" }
        val o = json("https://api.aniskip.com/v2/skip-times/$mal/$episode?$types&episodeLength=$sec") as? JsonObject ?: return emptyList()
        if ((o["found"] as? JsonPrimitive)?.booleanOrNull != true) return emptyList()
        return (o["results"] as? JsonArray).orEmpty().mapNotNull { r ->
            val ro = r as? JsonObject ?: return@mapNotNull null
            val iv = ro["interval"] as? JsonObject
            val start = num(iv, "startTime") ?: return@mapNotNull null
            val end = num(iv, "endTime") ?: return@mapNotNull null
            val kind = when ((ro["skipType"] as? JsonPrimitive)?.contentOrNull) { "ed", "mixed-ed" -> SkipKind.Outro; "recap" -> SkipKind.Recap; else -> SkipKind.Intro }
            if (end > start) SkipSegment(kind, (start * 1000).toLong(), (end * 1000).toLong()) else null
        }.sortedBy { it.startMs }
    }
}
