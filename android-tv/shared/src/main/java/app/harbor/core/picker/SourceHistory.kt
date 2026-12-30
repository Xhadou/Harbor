package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.double
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import java.security.MessageDigest

internal fun sha256(text: String): String =
    MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(java.util.Locale.ROOT, it) }

/**
 * What a source is known by when it is looked for again (playback-history.ts): its torrent, addon, release and
 * quality. Its link is kept as a digest only, as it can hold an addon's key.
 */
data class PlayedSource(
    val infoHash: String? = null,
    val fileIdx: Double? = null,
    val addonId: String? = null,
    val link: String? = null,
    val parsedTitle: String? = null,
    val resolution: String? = null,
    val releaseGroup: String? = null,
    val source: String? = null,
    val languages: List<String> = emptyList(),
    val size: Double? = null,
    val bingeGroup: String? = null,
    val savedAt: Long = 0,
) {
    internal val json: JsonObject
        get() = buildJsonObject {
            put("savedAt", JsonPrimitive(savedAt))
            for ((key, value) in listOf(
                "infoHash" to infoHash, "addonId" to addonId, "urlFingerprint" to link, "parsedTitle" to parsedTitle, "resolution" to resolution,
                "releaseGroup" to releaseGroup, "source" to source, "bingeGroup" to bingeGroup,
            )) if (value != null) put(key, JsonPrimitive(value))
            fileIdx?.let { put("fileIdx", JsonPrimitive(it)) }
            size?.let { put("size", JsonPrimitive(it)) }
            if (languages.isNotEmpty()) put("audioLanguages", JsonArray(languages.map(::JsonPrimitive)))
        }

    /** A path or a link alone can't tell the same release in the next episode. */
    internal val isOnline: Boolean get() = listOf(infoHash, addonId, bingeGroup, releaseGroup).any { !it.isNullOrEmpty() }

    // Is it this one

    internal fun isOffered(by: AddonStream): Boolean =
        !addonId.isNullOrEmpty() && (identity(by.addonId) == addonId || by.contributors?.any { identity(it.id) == addonId } == true)

    private fun sameTorrent(s: ParsedStream): Boolean? =
        if (infoHash.isNullOrEmpty() || s.infoHash.isNullOrEmpty()) null else infoHash.equals(s.infoHash, ignoreCase = true)

    private fun sameFile(s: ParsedStream): Boolean = fileIdx == null || s.fileIdx == null || fileIdx == s.fileIdx
    private val hasGroup: Boolean get() = !releaseGroup.isNullOrEmpty()

    /** The very same file. */
    fun isFile(s: ParsedStream): Boolean {
        sameTorrent(s)?.let { return it && sameFile(s) }
        if (isOffered(s.stream) && !parsedTitle.isNullOrEmpty() && s.parsedTitle == parsedTitle && resolution == s.resolution.text &&
            source == s.source.text && sameFile(s) && (size == null || s.size == null || size == s.size)
        ) return true
        return link != null && !s.url.isNullOrEmpty() && digest(s.url!!) == link
    }

    /** The same torrent or binge group, else the same quality of the same kind from the same addon. */
    internal fun isSource(s: ParsedStream): Boolean {
        sameTorrent(s)?.let { return it }
        val theirs = s.behaviorHints?.bingeGroup
        if (!bingeGroup.isNullOrEmpty() && !theirs.isNullOrEmpty()) return theirs == bingeGroup
        return isOffered(s.stream) && resolution == s.resolution.text && source == s.source.text
    }

    /** Both name a language, and share none. */
    private fun otherDub(s: ParsedStream): Boolean {
        val mine = languages.filter { it != "Multi" }
        val theirs = s.audioLanguages.filter { it != "Multi" }
        return mine.isNotEmpty() && theirs.isNotEmpty() && mine.none(theirs::contains)
    }

    private fun otherQuality(s: ParsedStream): Boolean = !resolution.isNullOrEmpty() && resolution != s.resolution.text

    /** Surely the release of the last episode: not only its addon and quality. */
    fun isRelease(s: ParsedStream): Boolean {
        if (otherQuality(s) || otherDub(s)) return false
        if (sameTorrent(s) == true) return true
        if (!bingeGroup.isNullOrEmpty() && s.behaviorHints?.bingeGroup == bingeGroup) return true
        return hasGroup && s.releaseGroupNormalized == releaseGroup
    }

    /** The release, else what the same addon has of its quality and dub. */
    internal fun isLikeIt(s: ParsedStream): Boolean {
        if (isRelease(s)) return true
        if (!isOffered(s.stream) || otherDub(s) || otherQuality(s)) return false
        if (hasGroup && !s.releaseGroupNormalized.isNullOrEmpty()) return s.releaseGroupNormalized == releaseGroup
        return source.isNullOrEmpty() || source == s.source.text
    }

    /** Of those that fit the one of its addon, then of its group and dub, then of its quality. */
    fun nearest(list: List<ScoredStream>, fits: (ParsedStream) -> Boolean): ScoredStream? {
        val mine = languages.filter { it != "Multi" }
        return list.filter { fits(it.parsed) }.maxByOrNull {
            val s = it.parsed
            (if (isOffered(s.stream)) 4 else 0) + (if (hasGroup && s.releaseGroupNormalized == releaseGroup) 2 else 0) +
                (if (mine.any(s.audioLanguages::contains)) 2 else 0) + (if (resolution == s.resolution.text) 1 else 0)
        }
    }

    /** The very file where it is still offered, by its own addon before others that repeat it; else its release. */
    fun remembered(list: List<ScoredStream>): ScoredStream? {
        val served = list.filter { isOffered(it.stream) }
        return served.firstOrNull { isFile(it.parsed) } ?: nearest(served, ::isRelease) ?: list.firstOrNull { isFile(it.parsed) } ?: nearest(list, ::isRelease)
    }

    companion object {
        fun of(p: ParsedStream) = PlayedSource(
            infoHash = p.infoHash, fileIdx = p.fileIdx, addonId = p.addonId.ifEmpty { null }?.let(::identity), link = p.url?.let(::digest),
            parsedTitle = p.parsedTitle.ifEmpty { null }, resolution = p.resolution.text, releaseGroup = p.releaseGroupNormalized, source = p.source.text,
            languages = p.audioLanguages, size = p.size, bingeGroup = p.behaviorHints?.bingeGroup,
        )

        /** The names are the released app's own. */
        internal fun of(json: JsonElement?): PlayedSource? {
            val o = json.obj ?: return null
            return PlayedSource(
                infoHash = o["infoHash"].string, fileIdx = o["fileIdx"].double, addonId = o["addonId"].string?.let(::identity),
                link = o["urlFingerprint"].string ?: o["url"].string?.let(::digest), parsedTitle = o["parsedTitle"].string,
                resolution = o["resolution"].string, releaseGroup = o["releaseGroup"].string, source = o["source"].string,
                languages = o["audioLanguages"].array.orEmpty().mapNotNull { it.string }, size = o["size"].double, bingeGroup = o["bingeGroup"].string,
                savedAt = o["savedAt"].looseDouble?.toLong() ?: return null,
            )
        }

        internal fun digest(url: String): String? =
            if (url.isEmpty() || url.startsWith("/") || url.startsWith("file:", ignoreCase = true)) null else sha256(url)

        fun identity(id: String): String = if ("//" in id && !id.startsWith("harbor-plugin://")) "playback-private:" + (digest(id) ?: "") else id
    }
}

/**
 * The sources videos were last played from, on this device: each profile's by episode and by title for 30 days, and
 * for the whole device the one a season is watched from, for 120 (playback-history.ts, season-lock.ts).
 */
class SourceHistory(private val store: Store, private val now: () -> Long = System::currentTimeMillis) {
    private fun read(key: String, days: Int): Map<String, JsonElement> {
        val now = now()
        return store.objectAt(key).filterValues { v -> v.at("savedAt").looseDouble?.let { now - it <= days * day } == true }
    }

    private fun put(source: PlayedSource, name: String, key: String, days: Int, most: Int) {
        val all = read(key, days) + (name to source.copy(savedAt = now()).json)
        store.set(key, JsonObject(newest(all, most)).toString())
    }

    private fun newest(all: Map<String, JsonElement>, most: Int): Map<String, JsonElement> =
        if (all.size <= most) all else all.entries.sortedByDescending { it.value.at("savedAt").looseDouble ?: 0.0 }.take(most).associate { it.toPair() }

    /**
     * `locks`: the profile keeps a season to its source. `standsIn`: its addon was only late, and is asked for the
     * next episode as before.
     */
    @Synchronized fun note(source: PlayedSource, profile: String, title: String, season: Int?, episode: Int?, locks: Boolean, standsIn: Boolean = false) {
        if (title.isEmpty() || title.startsWith("local:") || title.startsWith("iptv:") || (!source.isOnline && source.link == null)) return
        put(source, key(title, season, episode), playedKey(profile), days = 30, most = 200)
        if (standsIn) return
        if (source.isOnline) put(source, title, seriesKey(profile), days = 30, most = 200)
        if (locks && episode != null) put(source, seasonKey(title, season), seasons, days = 120, most = 300)
    }

    /** What this very video was played from. */
    fun played(profile: String, title: String, season: Int?, episode: Int?): PlayedSource? =
        PlayedSource.of(read(playedKey(profile), days = 30)[key(title, season, episode)])

    /** What the title was last played from, whichever episode. */
    fun last(profile: String, title: String): PlayedSource? {
        PlayedSource.of(read(seriesKey(profile), days = 30)[title])?.takeIf { it.isOnline }?.let { return it }
        return read(playedKey(profile), days = 30).filterKeys { it == title || it.startsWith("$title|") }
            .values.mapNotNull(PlayedSource::of).filter { it.isOnline }.maxByOrNull { it.savedAt }
    }

    /** What the season is watched from, where a season keeps to its source. */
    fun season(title: String, season: Int?): PlayedSource? {
        val all = read(seasons, days = 120)
        return PlayedSource.of(all[seasonKey(title, season)] ?: all["$title|all"])
    }

    /** It turned out a placeholder: the video isn't tried with it again. */
    @Synchronized fun drop(s: ParsedStream, profile: String, title: String, season: Int?, episode: Int?) {
        if (played(profile, title, season, episode)?.isFile(s) != true) return
        store.set(playedKey(profile), JsonObject(read(playedKey(profile), days = 30) - key(title, season, episode)).toString())
    }

    /** The profile was deleted. What seasons are watched from is the device's, as in the released app. */
    fun forget(profile: String) {
        store.remove(playedKey(profile))
        store.remove(seriesKey(profile))
    }

    companion object {
        const val day = 24 * 60 * 60 * 1000L
        internal const val seasons = "sources.seasons"
        internal fun playedKey(profile: String) = "sources.played.$profile"
        internal fun seriesKey(profile: String) = "sources.series.$profile"

        /** An anime listing counts its episodes itself, so its source stands for all of it. */
        fun isAnimeListing(id: String): Boolean = listOf("kitsu:", "mal:", "anilist:", "anidb:").any(id::startsWith)

        private fun key(title: String, season: Int?, episode: Int?): String = if (season == null || episode == null) title else "$title|s${season}e$episode"
        private fun seasonKey(title: String, season: Int?): String = if (season == null || isAnimeListing(title)) "$title|all" else "$title|s$season"
    }
}
