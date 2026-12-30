package app.harbor.tv

import app.harbor.core.base.tr
import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/*
 * Continue Watching past the end of an episode, and where its titles come from (ContinueNext.swift):
 * what the row does with a show whose last episode is done, by the profile's own settings.
 */

/** Which of Continue Watching a page shows: anime can be kept to its own page. */
enum class ContinueKind { All, Titles, Anime }

internal fun JsonElement?.obj(): JsonObject? = this as? JsonObject
internal fun JsonElement?.arr(): JsonArray? = this as? JsonArray
internal fun JsonObject?.string(k: String): String? = (this?.get(k) as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.takeIf { it.isNotBlank() }
internal fun JsonObject?.bool(k: String): Boolean? = (this?.get(k) as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
internal fun JsonObject?.long(k: String): Long? = (this?.get(k) as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.takeIf(Double::isFinite)?.toLong() }
internal fun JsonObject?.int(k: String): Int? = long(k)?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt()

data class ContinueRules(
    /** A finished episode's card moves on to the next one. */
    val advances: Boolean = true,
    /** A show leaves the row once everything out has been watched, and is back with the next episode. */
    val hidesCaughtUp: Boolean = true,
    /** Counts down to the next episode instead of hiding. */
    val counts: Boolean = false,
    val playsUnreleased: Boolean = true,
    val animeApart: Boolean = true,
    val library: Boolean = true,
    val downloads: Boolean = true,
    val trackers: Set<Tracker> = emptySet(),
    val publicMeta: Boolean = false,
    /** Taking a title off the row also forgets its place at the trackers. */
    val clearsTrackers: Boolean = false,
) {
    /** What the row needs a show's page for; with none of it a finished episode's card just goes. */
    val looksAhead: Boolean get() = advances || hidesCaughtUp || counts

    companion object {
        /** `apart`: the row is kept private to the profile, so nothing shared feeds it. */
        fun of(settings: JsonObject?, apart: Boolean): ContinueRules {
            fun flag(key: String, standard: Boolean) = settings.bool(key) ?: standard
            val sources = settings?.get("cwSources").obj()
            return ContinueRules(
                advances = flag("cwAdvanceNext", true),
                hidesCaughtUp = flag("cwHideCaughtUp", true),
                counts = settings.string("animeCwEnd") == "timer",
                playsUnreleased = flag("cwPlayUnreleased", true),
                animeApart = flag("animeOnlyInAnimeRoom", true),
                library = apart || sources.bool("library") ?: true,
                downloads = sources.bool("local") ?: true,
                trackers = if (apart) emptySet() else listOf(Tracker.Trakt to "trakt", Tracker.Simkl to "simkl").filter { sources.bool(it.second) == true }.mapTo(LinkedHashSet()) { it.first },
                publicMeta = !apart && sources.bool("publicmetadb") == true,
                clearsTrackers = !apart && flag("cwClearProviderProgress", false),
            )
        }
    }
}

/** What becomes of a show's card when its episode is done. */
sealed interface AfterEpisode {
    data object Stays : AfterEpisode
    data class Moves(val to: Video) : AfterEpisode
    /** The next one isn't out yet; null where nobody says which it is. */
    data class Waits(val next: Video?) : AfterEpisode
    data object Leaves : AfterEpisode
}

/** `watched` and `hidden` are "season:episode" keys; `episodes` the show's whole list. */
internal fun ContinueRules.after(
    item: LibItem, episodes: List<Video>, watched: Set<String>, hidden: Set<String> = emptySet(), now: Long, anime: Boolean,
): AfterEpisode {
    val at = item.state?.video_id
    val (season, episode) = seasonEpisode(item._id, at) ?: (item.state?.season to item.state?.episode)
    val list = episodes.filter { if (season == 0) it.season == 0 else it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    if (list.isEmpty()) return AfterEpisode.Stays
    val i = list.indexOfFirst { it.id == at }.takeIf { it >= 0 } ?: list.indexOfFirst { it.season == season && it.episode == episode }
    if (i < 0) return if (counts) AfterEpisode.Waits(null) else AfterEpisode.Leaves
    val later = list.drop(i + 1).filter { it.key !in hidden }
    var next = later.firstOrNull { it.key !in watched } ?: return if (counts && !hidesCaughtUp) AfterEpisode.Waits(null) else AfterEpisode.Leaves
    // Watched ahead into a later season: the one right after is still the next.
    if (next.season > later.first().season) next = later.first()
    val day = next.outAt
    // A season nobody has given a date yet is only a placeholder.
    if (day <= 0 && !anime && next.season > list[i].season) return AfterEpisode.Leaves
    // Anime lists often leave dates out: one before an episode that is out, is out too.
    val out = if (day > 0) day <= now else !anime || list.indexOfLast { it.outAt in 1..now } >= list.indexOf(next)
    return when {
        out -> AfterEpisode.Moves(next)
        counts -> AfterEpisode.Waits(next)
        hidesCaughtUp -> AfterEpisode.Leaves
        else -> AfterEpisode.Stays
    }
}

/** The card of a finished episode once the rules have had their say; null where it leaves the row. */
internal fun ContinueRules.card(item: LibItem, after: AfterEpisode, now: Long, point: Double?): LibItem? = when (after) {
    AfterEpisode.Leaves -> null
    AfterEpisode.Stays -> item.takeUnless { it.finishedLately(now, point) }
    is AfterEpisode.Moves -> if (advances) item.movedTo(after.to) else item
    is AfterEpisode.Waits -> (after.next?.let(item::movedTo) ?: item).copy(airs = after.next?.released.orEmpty())
}

/** When the episode a card waits for comes; 0 where nobody says, null for a card that waits for none. */
internal fun airsAt(item: LibItem): Long? = item.airs?.let { Video(released = it).outAt }

/** The row as the device's own home screen shows it: a card there plays, so none that still waits for its episode. */
internal fun List<LibItem>.outBy(now: Long): List<LibItem> = filter { i -> airsAt(i)?.let { it in 1..now } ?: true }

/** "in 2d 4h" until the episode of a card that waits for one is out; null for any other card. */
fun countdown(item: LibItem, now: Long): String? {
    val at = airsAt(item) ?: return null
    if (at <= 0) return tr("Airing soon")
    val minutes = (at - now) / 60_000
    if (minutes <= 0) return tr("Airing now")
    val days = minutes / 1440
    val hours = minutes / 60 % 24
    return when {
        days > 0 -> tr("in {days}d {hours}h", "days" to days, "hours" to hours)
        hours > 0 -> tr("in {hours}h {minutes}m", "hours" to hours, "minutes" to minutes % 60)
        else -> tr("in {minutes}m", "minutes" to minutes)
    }
}

/** A title left part-way at a tracker (lib/trakt/playback.ts, lib/simkl/playback.ts). */
data class TrackerPlace(
    val item: LibItem,
    /** Null: PublicMetaDB. */
    val tracker: Tracker?,
    /** The tracker's own name for the place, to forget it by. */
    val place: String? = null,
    val alternates: List<String> = emptyList(),
    val anime: Boolean = false,
) {
    /** As the card keeps it. */
    val from: String get() = tracker?.name?.lowercase() ?: PUBLIC_META

    companion object { const val PUBLIC_META = "publicmetadb" }
}

internal object TrackerPlaces {
    private const val FILM_MS = 6_300_000L
    private const val EPISODE_MS = 2_640_000L

    fun trakt(answer: JsonElement?): List<TrackerPlace> {
        val seen = HashSet<String>()
        return answer.arr().orEmpty().mapNotNull { raw ->
            val o = raw.obj() ?: return@mapNotNull null
            val share = share(o).takeIf { it > 0 && it <= 99.9 } ?: return@mapNotNull null
            val film = if (o["episode"].obj() == null) o["movie"].obj() else null
            val node = film ?: o["show"].obj() ?: return@mapNotNull null
            val ids = node["ids"].obj() ?: return@mapNotNull null
            val imdb = ids.string("imdb")?.trim()?.lowercase()?.takeIf(::isImdb)
            val tmdb = number(ids["tmdb"])?.let { if (film != null) "tmdb:movie:$it" else "tmdb:tv:$it" }
            val id = imdb ?: tmdb ?: return@mapNotNull null
            val ep = if (film == null) o["episode"].obj() else null
            val item = item(id, film != null, node, share, o.string("paused_at"), ep.int("season"), ep.int("number") ?: ep.int("episode"))
            if (!seen.add("$id|${item.state?.season ?: -1}|${item.state?.episode ?: -1}")) return@mapNotNull null
            TrackerPlace(item, Tracker.Trakt, number(o["id"]), listOfNotNull(imdb, tmdb).filter { it != id })
        }
    }

    fun simkl(answer: JsonElement?): List<TrackerPlace> = answer.arr().orEmpty().mapNotNull { raw ->
        val o = raw.obj() ?: return@mapNotNull null
        val share = share(o).takeIf { it in 1.0..98.0 } ?: return@mapNotNull null
        val at = o.string("paused_at") ?: o.string("watched_at")
        val ep = o["episode"].obj()
        val show = o["show"].obj()
        val anime = o["anime"].obj()
        fun made(id: String, film: Boolean, node: JsonObject, s: Int? = null, e: Int? = null, anime: Boolean = false) =
            TrackerPlace(item(id, film, node, share, at, s?.takeIf { it > 0 }, e?.takeIf { it > 0 }), Tracker.Simkl, number(o["id"]), anime = anime)
        fun filmId(ids: JsonObject?) = ids.string("imdb")?.takeIf(::isImdb) ?: number(ids?.get("tmdb"))?.let { "tmdb:movie:$it" }
        o["movie"].obj()?.let { film -> return@mapNotNull filmId(film["ids"].obj())?.let { made(it, true, film) } }
        if (show == null && ep == null && anime != null) filmId(anime["ids"].obj())?.let { return@mapNotNull made(it, true, anime, anime = true) }
        val node = show ?: anime ?: return@mapNotNull null
        val ids = node["ids"].obj() ?: return@mapNotNull null
        val isAnime = show == null
        fun named(vararg kinds: String) = kinds.firstNotNullOfOrNull { k -> number(ids[k])?.let { "$k:$it" } }
        val own = if (isAnime) named("kitsu", "mal", "anilist") else null
        // A season-bound anime number doesn't belong with the whole show's id unless it was mapped.
        val mapped = isAnime && own == null
        val general = ids.string("imdb")?.takeIf(::isImdb) ?: number(ids["tmdb"])?.let { "tmdb:tv:$it" }
        val id = own ?: general ?: named("mal", "kitsu") ?: return@mapNotNull null
        val s = if (mapped) ep.int("tvdb_season") else ep.int("season") ?: if (isAnime) 1 else null
        val e = if (mapped) ep.int("tvdb_number") else ep.int("number") ?: ep.int("episode")
        if (mapped && (s == null || e == null)) return@mapNotNull null
        made(id, false, node, s, e, isAnime)
    }

    /** PublicMetaDB has titles by TMDB's number alone; `imdb` knows the id they go by here (publicmetadb/playback.ts). */
    fun publicMeta(places: List<PmdbPlace>, imdb: (String) -> String?): List<TrackerPlace> {
        val seen = HashSet<String>()
        return places.mapNotNull { p ->
            val n = p.target.tmdb?.takeIf { it > 0 } ?: return@mapNotNull null
            if (p.dur <= 0 || p.pos.toDouble() / p.dur !in 0.02..0.98) return@mapNotNull null
            val own = p.id(n)
            val id = imdb(own) ?: own
            val film = p.target.isMovie
            val at = isoOf(p.at)
            val s = p.target.season.takeUnless { film || p.target.episode == null }
            val e = p.target.episode.takeUnless { film || p.target.season == null }
            if (!seen.add("$id|${s ?: ""}:${e ?: ""}")) return@mapNotNull null
            val item = LibItem(
                _id = id, name = p.title ?: "${if (film) "Movie" else "Series"} ($n)", type = if (film) "movie" else "series", poster = p.poster, _mtime = at,
                state = LibState(timeOffset = p.pos, duration = p.dur, video_id = if (s != null) "$id:$s:$e" else id.takeIf { film }, season = s, episode = e, lastWatched = at),
            )
            TrackerPlace(item, null, p.id, if (id == own) emptyList() else listOf(own))
        }
    }

    /**
     * The trackers' places laid into the profile's own: the newer of two for one title counts.
     * `finished` says what is over; `gone` what was taken off the row, and when. The card of a
     * place that came from a tracker says so (`LibItem.from`).
     */
    fun merged(own: List<LibItem>, places: List<TrackerPlace>, gone: Map<String, Long>, finished: (LibItem) -> Boolean): List<LibItem> {
        val out = own.toMutableList()
        for (p in places) {
            if (finished(p.item) || (gone[p.item._id] ?: -1) >= activity(p.item)) continue
            val ids = setOf(p.item._id) + p.alternates
            val i = out.indexOfFirst { it._id in ids }
            if (i < 0) { out += p.item.copy(from = p.from, anime = p.anime); continue }
            val held = out[i]
            if (activity(p.item) <= activity(held)) continue
            // The title keeps the name, picture and id it has here.
            val s = p.item.state
            val state = if (held._id != p.item._id && s?.season != null && s.episode != null) s.copy(video_id = "${held._id}:${s.season}:${s.episode}") else s
            out[i] = held.copy(state = state, _mtime = p.item._mtime, from = p.from, anime = held.anime || p.anime)
        }
        return out.sortedByDescending(::activity)
    }

    fun activity(i: LibItem): Long = i.state?.lastWatched?.let(::isoMs)?.takeIf { it > 0 } ?: i.mtimeMs

    private fun share(o: JsonObject): Double = ((o["progress"] as? JsonPrimitive)?.doubleOrNull ?: 0.0).coerceIn(0.0, 100.0)

    private fun item(id: String, film: Boolean, node: JsonObject, share: Double, at: String?, season: Int?, episode: Int?): LibItem {
        val length = if (film) FILM_MS else EPISODE_MS
        val day = at ?: "1970-01-01T00:00:00.000Z"
        val placed = !film && (season ?: -1) >= 0 && (episode ?: -1) >= 0
        return LibItem(
            _id = id, name = node.string("title") ?: "Untitled", type = if (film) "movie" else "series",
            poster = if (isImdb(id)) "https://images.metahub.space/poster/small/$id/img" else null, _mtime = day,
            state = LibState(
                timeOffset = Math.round(share / 100 * length), duration = length, video_id = if (placed) "$id:$season:$episode" else id.takeIf { film },
                season = season.takeIf { placed }, episode = episode.takeIf { placed }, lastWatched = day,
            ),
        )
    }

    private val IMDB = Regex("tt\\d+")
    private fun isImdb(s: String) = IMDB.matches(s)
    private fun number(v: JsonElement?): String? = (v as? JsonPrimitive)?.let { p -> if (p.isString) p.contentOrNull?.takeIf { it.isNotBlank() } else (p.longOrNull ?: p.doubleOrNull?.toLong())?.toString() }
}

/** Tracker places taken off the row: they stay away until the title is played again. */
internal class TrackerDismissals(private val prefs: SharedPreferences, profile: String) {
    private val key = "harbor.cwtrackers.$profile"

    val all: Map<String, Long>
        get() = prefs.getString(key, null)?.let { runCatching { Parser.parseToJsonElement(it) as? JsonObject }.getOrNull() }
            ?.let { o -> o.keys.associateWith { o.long(it) ?: 0L } }.orEmpty()

    fun add(ids: Collection<String>, now: Long) {
        val next = (all + ids.associateWith { now }).entries.sortedWith(compareByDescending<Map.Entry<String, Long>> { it.value }.thenByDescending { it.key }).take(300)
        prefs.edit().putString(key, buildJsonObject { next.forEach { (k, v) -> put(k, v) } }.toString()).apply()
    }
}

/** Whether what `profile` watches is kept apart from the Stremio account it shares with others here (TitleLibrary.swift). */
internal fun watchesApart(profile: TvProfile, among: List<TvProfile>, settings: JsonObject?): Boolean {
    val holder = loginHolder(among, profile.syncId)
    if (among.none { it.syncId != profile.syncId && loginHolder(among, it.syncId) == holder }) return false
    return settings.bool("cwPerProfile") == true || (librariesSeparate(settings) && holder != profile.syncId)
}

/** On unless chosen off; settings from before that was the default read as on. */
internal fun librariesSeparate(settings: JsonObject?): Boolean = settings.bool("_libraryPerProfileV1") != true || settings.bool("libraryPerProfile") != false
