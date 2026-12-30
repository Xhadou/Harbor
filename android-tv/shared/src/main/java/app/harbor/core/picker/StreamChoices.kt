package app.harbor.core.picker

import app.harbor.core.streams.CustomStreamFilter
import app.harbor.core.streams.CustomStreamFilters
import app.harbor.core.streams.JS
import app.harbor.core.streams.MediaKind
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.TrustOptions
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.bool
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.string
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * What a profile's settings say about its sources: how strictly they are checked, which come
 * first, and how long an addon may take (episode-pipeline-input.ts, play-picker.tsx).
 */
data class StreamChoices(
    val safety: Safety = Safety.strict,
    val languages: List<String> = emptyList(),
    val onlyMyLanguages: Boolean = false,
    val addonOrder: Boolean = true,
    val addonTimeout: Double = 30.0,
    /** The addons put in order, by key. */
    val priority: List<String> = emptyList(),
    val filter: CustomStreamFilter? = null,
    /** Megabits a second the line can carry; sources that need more rank lower. */
    val bandwidth: Double? = null,
) {
    enum class Safety { strict, balanced, off }

    /** What was asked for, for the checks: the title, its year, and the episode of a show. */
    data class Asked(
        val type: String,
        val id: String,
        val name: String,
        val year: Int? = null,
        val genres: List<String> = emptyList(),
        val season: Int? = null,
        val episode: Int? = null,
        /** What its details and its numbers elsewhere add to the checks. */
        val facts: AskedFacts? = null,
    )

    internal fun trust(asked: Asked): TrustOptions {
        // An anime listing numbers its episodes its own way, so a file's season and episode can't be held against it.
        val own = !asked.id.startsWith("tt") && !asked.id.startsWith("tmdb:")
        val f = asked.facts
        return TrustOptions(
            kind = if (asked.type == "movie") MediaKind.movie else MediaKind.series, expectedTitle = asked.name, expectedYear = asked.year,
            expectedSeason = if (f != null) f.season else if (own) null else asked.season,
            expectedEpisode = if (f != null) f.episode else if (own) null else asked.episode,
            releaseDate = f?.released, allowSeasonPacks = safety != Safety.strict, strict = safety == Safety.strict,
            disabled = safety == Safety.off || f?.native == true || f?.embedded?.isNotEmpty() == true,
            isAnime = f?.isAnime ?: isAnime(asked.id, asked.genres), expectedTitles = f?.titles,
        )
    }

    /** The part of the list the settings let through; all of it when nothing would be left. */
    internal fun narrowed(list: List<ScoredStream>): List<ScoredStream> {
        var out = list
        if (onlyMyLanguages && languages.isNotEmpty()) out = out.filter { speaks(it.parsed.audioLanguages, languages) }.ifEmpty { out }
        if (filter != null) out = out.filter { CustomStreamFilters.matches(it.parsed, filter) }.ifEmpty { out }
        return out
    }

    companion object {
        /** From the profile's settings document. Fields it doesn't know are none of its business. */
        fun of(settings: JsonObject?): StreamChoices {
            if (settings == null) return StreamChoices()
            return StreamChoices(
                safety = Safety.entries.firstOrNull { it.name == settings["streamFilterLevel"].string } ?: Safety.strict,
                languages = settings["preferredLanguages"].array.orEmpty().mapNotNull { it.string },
                onlyMyLanguages = settings["requirePreferredLanguage"].bool ?: false,
                addonOrder = (settings["streamSort"].string ?: "addon") == "addon",
                addonTimeout = (settings["addonTimeoutSec"].looseDouble ?: 30.0).coerceIn(8.0, 120.0),
                priority = StreamPriorityList.read(settings).map { it.key },
                filter = CustomStreamFilters.active(settings),
                bandwidth = settings["bandwidthMbps"].looseDouble?.takeIf { it > 0 },
            )
        }

        /** A source that names no language, or several, counts as a match. */
        internal fun speaks(audio: List<String>, languages: List<String>): Boolean =
            audio.isEmpty() || "Multi" in audio || audio.any { a -> languages.any { JS.lowercased(a).startsWith(JS.lowercased(it)) } }
    }
}

// The saved stream filters as settings hold them (`customStreamFilters`, `activeStreamFilterId`). What is changed is
// given back as the fields to write; the rest of the document, and of a filter, stays as it was.

private const val filtersField = "customStreamFilters"
private const val activeField = "activeStreamFilterId"

/** Null without an id. */
fun CustomStreamFilter.Companion.of(o: JsonElement): CustomStreamFilter? {
    fun list(field: String) = o.at(field).array?.mapNotNull { it.string }
    return CustomStreamFilter(
        id = o.at("id").string ?: return null, name = o.at("name").string ?: "", resolution = list("resolution"), source = list("source"),
        codec = list("codec"), audio = list("audio"), requireHdr = o.at("requireHdr").bool, cachedOnly = o.at("cachedOnly").bool,
        minSeeders = o.at("minSeeders").looseDouble, maxSizeGb = o.at("maxSizeGb").looseDouble,
    )
}

/** The filter over `kept`, what was stored for it, so a field a newer build added stays. */
fun CustomStreamFilter.json(kept: JsonObject? = null): JsonObject {
    fun list(v: List<String>?) = JsonArray(v.orEmpty().map(::JsonPrimitive))
    fun number(v: Double?): JsonPrimitive = if (v != null && v == Math.rint(v)) JsonPrimitive(v.toLong()) else JsonPrimitive(v)
    return JsonObject(
        kept.orEmpty() + mapOf(
            "id" to JsonPrimitive(id), "name" to JsonPrimitive(name), "resolution" to list(resolution), "source" to list(source), "codec" to list(codec),
            "audio" to list(audio), "requireHdr" to JsonPrimitive(requireHdr ?: false), "cachedOnly" to JsonPrimitive(cachedOnly ?: false),
            "minSeeders" to number(minSeeders), "maxSizeGb" to number(maxSizeGb),
        ),
    )
}

fun CustomStreamFilters.saved(settings: JsonObject?): List<CustomStreamFilter> =
    settings?.get(filtersField).array.orEmpty().mapNotNull { CustomStreamFilter.of(it) }

/** The filter in use: the picked one, unless it asks for nothing. */
fun CustomStreamFilters.active(settings: JsonObject?): CustomStreamFilter? {
    val id = settings?.get(activeField).string ?: return null
    return saved(settings).firstOrNull { it.id == id && !isEmpty(it) }
}

/** Saves `filter`, which is then the one in use; an empty one never is. */
fun CustomStreamFilters.saving(filter: CustomStreamFilter, settings: JsonObject?): Map<String, JsonElement> {
    val list = settings?.get(filtersField).array.orEmpty().toMutableList()
    val at = list.indexOfFirst { it.at("id").string == filter.id }
    if (at >= 0) list[at] = filter.json(kept = list[at] as? JsonObject) else list += filter.json()
    val now = active(settings)?.id
    val next = if (isEmpty(filter)) now.takeIf { it != filter.id } else filter.id
    return mapOf(filtersField to JsonArray(list), activeField to JsonPrimitive(next))
}

fun CustomStreamFilters.removing(id: String, settings: JsonObject?): Map<String, JsonElement> {
    val left = JsonArray(settings?.get(filtersField).array.orEmpty().filter { it.at("id").string != id })
    return if (settings?.get(activeField).string == id) mapOf(filtersField to left, activeField to JsonPrimitive(null as String?)) else mapOf(filtersField to left)
}

/** `streamPriority`: the addons the viewer put in order, by key and name. */
object StreamPriorityList {
    const val field = "streamPriority"

    data class Entry(val key: String, val name: String)

    fun read(settings: JsonObject?): List<Entry> =
        settings?.get(field).array.orEmpty().mapNotNull { e -> e.at("key").string?.let { Entry(it, e.at("name").string ?: it) } }

    fun json(list: List<Entry>): JsonArray =
        JsonArray(list.take(64).map { JsonObject(mapOf("key" to JsonPrimitive(it.key), "name" to JsonPrimitive(it.name))) })
}
