package app.harbor.tv

import app.harbor.core.streams.AddonStream
import java.util.concurrent.TimeUnit
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.counted
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.last
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

val Parser = Json {
    ignoreUnknownKeys = true
    coerceInputValues = true
    isLenient = true
    explicitNulls = false
}

/** A server that answered, but not with what was asked for. */
class HttpError(val code: Int) : IllegalStateException("HTTP $code")

/** Nobody asked has details for the title; anything else means that somebody couldn't be reached. */
class NoDetails : IllegalStateException("no details")

/** An answer's words; one longer than `most` counts as none, and no more than that is read of it. */
internal fun okhttp3.ResponseBody.text(most: Long?): String {
    if (most != null && source().request(most + 1)) throw java.io.IOException("too long")
    return string()
}

object Net {
    /** What everything asks with. Another one only where a build for trying things out puts its own services in. */
    @Volatile var client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .addInterceptor(NearDoor())
        .counted(UsageBook.Kind.other)
        .build()

    /** Keeps in `folder` the answers anybody could have asked for ([anybodys]), for as long as their server says. */
    @Synchronized fun keep(folder: java.io.File) {
        if (client.cache == null) client = keeping(client, folder)
    }

    /** `base` with a disk cache that takes what `open` lets it: every other answer is marked not to be stored. */
    internal fun keeping(base: OkHttpClient, folder: java.io.File, open: (Request) -> Boolean = ::anybodys): OkHttpClient =
        base.newBuilder().cache(okhttp3.Cache(folder, KEPT_BYTES)).addNetworkInterceptor { chain ->
            val answer = chain.proceed(chain.request())
            if (open(chain.request())) answer else answer.newBuilder().header("Cache-Control", "no-store").build()
        }.build()

    /**
     * Whether an answer may be written to disk, the address with it. Only Cinemeta and Harbor's titles, which
     * ask for no sign-in or key: never an account, a debrid service, a tracker or an addon, whose addresses can
     * hold keys (TMDB's do). What was searched for isn't written down either, nor a list
     * of the titles somebody follows.
     */
    internal fun anybodys(request: Request): Boolean {
        val url = request.url
        if (!url.isHttps || url.query != null || url.username.isNotEmpty() || url.password.isNotEmpty()) return false
        if (request.header("Authorization") != null || request.header("Cookie") != null) return false
        if (url.pathSegments.any { it.startsWith("search=") || "Ids=" in it }) return false
        return when (url.host) {
            "v3-cinemeta.strem.io", "cinemeta-catalogs.strem.io" -> true
            HARBOR_TITLES.removePrefix("https://"), HARBOR_SERVICE.removePrefix("https://") -> url.pathSegments.first() == "titles"
            else -> false
        }
    }

    private const val KEPT_BYTES = 20L shl 20

    /** `most`: the most bytes taken of an answer, for an address anybody may have typed. A longer one counts as none. */
    suspend fun get(url: String, most: Long? = null): String = withContext(Dispatchers.IO) {
        client.newCall(Request.Builder().url(url).build()).execute().use {
            if (!it.isSuccessful) throw HttpError(it.code)
            it.body!!.text(most)
        }
    }

    suspend fun post(url: String, json: String): String = withContext(Dispatchers.IO) {
        val body = json.toRequestBody("application/json".toMediaType())
        client.newCall(Request.Builder().url(url).post(body).build()).execute().use {
            it.body!!.string()
        }
    }
}

@Serializable
data class LibState(
    val timeOffset: Long = 0,
    val duration: Long = 0,
    val video_id: String? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val flaggedWatched: Int = 0,
    val timesWatched: Int = 0,
    /** Stremio's watched-episodes field ("anchorVideoId:anchorLength:base64"), see WatchedBits. */
    val watched: String? = null,
    /** When an episode or the film was last played (ISO), for new episodes since then. */
    val lastWatched: String? = null,
    /** How far the last playback got, also once the saved place was cleared. */
    val timeWatched: Long = 0,
)

@Serializable
data class LibItem(
    val _id: String,
    val name: String = "",
    val type: String = "",
    val poster: String? = null,
    val removed: Boolean = false,
    val temp: Boolean = false,
    val _mtime: String = "",
    val state: LibState? = null,
    /** Continue Watching has gone on to this episode: it is one to start, not a place that was saved. */
    val upNext: Boolean = false,
    /** When the episode the card waits for comes (ISO); empty where nobody says, null where it waits for none. */
    val airs: String? = null,
    /** The episode's own picture, where Continue Watching found the episode. */
    val still: String? = null,
    val anime: Boolean = false,
    /** The tracker it was left part-way at (`trakt`, `simkl`, `publicmetadb`), when its place is from there. */
    val from: String? = null,
) {
    /** Watched share, 0..1, for the progress line under a card. */
    val progress: Float
        get() = state?.let { if (it.duration > 0) (it.timeOffset.toFloat() / it.duration).coerceIn(0f, 1f) else 0f } ?: 0f

    // A title watched without adding it to the library is stored removed + temp (Stremio's own
    // rule, and the Mac's isCwMember): it still belongs in Continue Watching.
    /** Left part-way, short of the profile's watched `point` where it chose one. */
    fun inProgress(point: Double?): Boolean = (!removed || temp) && (state?.timeOffset ?: 0) > 0 && when {
        type == "movie" -> !movieDoneWith(state!!.timeOffset, state.duration, state.flaggedWatched > 0, point)
        point != null -> !positionFinished(state!!.timeOffset, state.duration, point)
        else -> progress < 0.95f
    }

    val mtimeMs: Long
        get() = isoMs(_mtime)
}

data class Video(
    val id: String = "",
    val title: String? = null,
    val name: String? = null,
    val season: Int = 0,
    val episode: Int = 0,
    val thumbnail: String? = null,
    val overview: String? = null,
    /** Sources some addons give along with the details. */
    val streams: List<AddonStream>? = null,
    val released: String? = null,
    /** Where it aired in the show IMDb knows: an anime addon counts each entry from 1, though it may be the show's fourth season. */
    val imdbSeason: Int? = null,
    val imdbEpisode: Int? = null,
) {
    val label: String get() = title ?: name ?: "Episode $episode"
    /** How watched episodes are listed. */
    val key: String get() = "$season:$episode"
}

@Serializable
data class Meta(
    val id: String = "",
    val type: String = "",
    val name: String = "",
    val poster: String? = null,
    val background: String? = null,
    val logo: String? = null,
    val description: String? = null,
    val releaseInfo: String? = null,
    val imdbRating: String? = null,
    val runtime: String? = null,
    val imdb_id: String? = null,
    val genres: List<String> = emptyList(),
    @Transient val videos: List<Video> = emptyList(),
    /** YouTube trailers, best first, as Cinemeta lists them. */
    val trailerStreams: List<TrailerStream> = emptyList(),
    /** The cast by name, as Cinemeta lists it: what the page shows when TMDB can't be asked. */
    val cast: List<String> = emptyList(),
    /** The day it came or comes out ("2026-12-30" or a full instant), where its list says. */
    val released: String? = null,
    /** The video a title without a list of them is played as (behaviorHints.defaultVideoId). */
    val defaultVideo: String? = null,
    /** The addon whose list or details it came from, as the picker's `Addon.origin` has it. */
    val origin: String? = null,
    /** TMDB's number for it, where who told of the title knows it. */
    val tmdb: Long? = null,
)

/** A TMDB collection: a saga's films, oldest first. */
class TmdbCollection(val id: Long, val name: String, val overview: String?, val poster: String?, val backdrop: String?, val parts: List<Meta>)

/** `id` is TMDB's, for the person's page; Cinemeta's names have none. */
class CastMember(val name: String, val character: String, val photo: String?, val id: Long? = null)

/** A person's page: who they are, and their work as rows of titles. */
class Person(
    val name: String, val photo: String?, val department: String?, val born: String?, val died: String?,
    val place: String?, val bio: String?, val rows: List<Row>,
)

/** What the title page adds from TMDB, as the Mac does: the cast, and More Like This. */
/**
 * What TMDB adds to a title page: the cast, related titles, its trailers, teasers and clips
 * (Trailers & More), and its age rating where the owner's region has one.
 */
class TitleExtras(val cast: List<CastMember>, val related: List<Meta>, val clips: List<Clip> = emptyList(), val rating: String? = null)

/** One of a title's videos on YouTube: "Official Trailer", "Teaser", a clip. */
data class Clip(val ytId: String, val name: String, val kind: String)

/**
 * TMDB, with the key the owner typed into Settings on their Mac (it reaches the TV sealed in
 * the profile's vault). The same requests as the Mac's tmdb-details.ts: an IMDb id is found
 * first, then the title with its credits, recommendations and similar titles in one call.
 * Errors never carry the URL out, since it holds the key.
 */
object Tmdb {
    private const val API = "https://api.themoviedb.org/3"
    private const val IMG = "https://image.tmdb.org/t/p"
    /** "tt123:movie" to "movie:550", so a title opened again needs one request, not two. */
    private val found = java.util.concurrent.ConcurrentHashMap<String, String>()

    private suspend fun json(key: String, path: String, query: String = ""): JsonObject? = runCatching {
        withContext(Dispatchers.Default) { Parser.parseToJsonElement(Net.get("$API/$path?api_key=$key$query")).jsonObject }
    }.getOrNull()

    /** "movie:550" or "tv:1399" for a title, or null when TMDB doesn't know it. */
    private suspend fun find(key: String, meta: Meta, told: Boolean = true): String? {
        Regex("^tmdb:(movie|tv):(\\d+)$").find(meta.id)?.let { return "${it.groupValues[1]}:${it.groupValues[2]}" }
        val kind = if (meta.type == "movie") "movie" else "tv"
        Regex("^tmdb:(\\d+)$").find(meta.id)?.let { return "$kind:${it.groupValues[1]}" }
        val tt = (meta.imdb_id ?: meta.id).takeIf { it.startsWith("tt") }?.substringBefore(':') ?: return null
        found["$tt:${meta.type}"]?.let { return it }
        // Said along with the details: asking what is known costs a trip.
        if (told) meta.tmdb?.let { return "$kind:$it" }
        val hits = json(key, "find/$tt", "&external_source=imdb_id") ?: return null
        val id = hits["${kind}_results"]?.jsonArray?.firstOrNull()?.jsonObject?.get("id")?.jsonPrimitive?.contentOrNull ?: return null
        return "$kind:$id".also { found["$tt:${meta.type}"] = it }
    }

    /** A series' cast across all its seasons is aggregate_credits; a film's is credits. */
    private fun credits(kind: String) = if (kind == "tv") "aggregate_credits" else "credits"
    private fun ratings(kind: String) = if (kind == "tv") "content_ratings" else "release_dates"

    /** `kidsOn` (today's date) keeps the related titles to what a kid profile may be shown. */
    suspend fun extras(key: String, meta: Meta, region: String = "US", kidsOn: String? = null): TitleExtras? {
        suspend fun details(title: String): JsonObject? = title.split(':').let { (kind, id) ->
            json(key, "$kind/$id", "&append_to_response=${credits(kind)},recommendations,similar,videos,${ratings(kind)}")
        }
        val first = find(key, meta) ?: return null
        var kind = first.substringBefore(':')
        // A number TMDB has since given up: it knows the title by another.
        val raw = details(first) ?: find(key, meta, told = false)?.takeIf { it != first }?.let { kind = it.substringBefore(':'); details(it) } ?: return null
        val credits = credits(kind)
        val ratings = ratings(kind)
        val cast = raw[credits]?.jsonObject?.get("cast")?.jsonArray.orEmpty().mapNotNull { e ->
            val c = e as? JsonObject ?: return@mapNotNull null
            val name = c["name"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val character = c["character"]?.jsonPrimitive?.contentOrNull
                ?: c["roles"]?.jsonArray?.mapNotNull { r -> r.jsonObject["character"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() } }?.joinToString(", ")
                ?: ""
            CastMember(name, character, c["profile_path"]?.jsonPrimitive?.contentOrNull?.let { "$IMG/w185$it" }, c["id"]?.jsonPrimitive?.longOrNull)
        }
        fun metas(list: String) = raw[list]?.jsonObject?.get("results")?.jsonArray.orEmpty()
            .filter { kidsOn == null || (it is JsonObject && kidSafeTmdb(it, kidsOn)) }.mapNotNull { titleMeta(it, kind) }
        // macOS shows one row: the recommendations, then the similar titles not already in it.
        val related = (metas("recommendations") + metas("similar")).distinctBy { it.id }.filter { it.poster != null }
        return TitleExtras(cast, related, clips(raw["videos"]?.jsonObject), rating(raw[ratings]?.jsonObject, kind, region))
    }

    /**
     * A title's YouTube videos, best first, as the Mac ranks them (tmdb-trailers.ts): official
     * trailers, trailers, official teasers, teasers, then clips and the rest; newest first within each.
     */
    private fun clips(videos: JsonObject?): List<Clip> {
        val order = listOf("Trailer", "Teaser", "Clip", "Featurette", "Behind the Scenes", "Bloopers")
        class V(val clip: Clip, val official: Boolean, val published: String)
        return videos?.get("results")?.jsonArray.orEmpty().mapNotNull { e ->
            val o = e as? JsonObject ?: return@mapNotNull null
            fun s(k: String) = o[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
            if (s("site") != "YouTube") return@mapNotNull null
            val kind = s("type")?.takeIf { it in order } ?: return@mapNotNull null
            V(Clip(s("key") ?: return@mapNotNull null, s("name") ?: kind, kind), o["official"]?.jsonPrimitive?.booleanOrNull == true, s("published_at").orEmpty())
        }.sortedWith(
            compareBy<V> { order.indexOf(it.clip.kind) * 2 + if (it.official) 0 else 1 }.thenByDescending { it.published },
        ).map { it.clip }.distinctBy { it.ytId }
    }

    /** The title's age rating in [region], else in the US: "PG-13", "TV-MA", "UA". */
    private fun rating(raw: JsonObject?, kind: String, region: String): String? {
        val all = raw?.get("results")?.jsonArray.orEmpty().mapNotNull { it as? JsonObject }
        fun of(country: String): String? {
            val r = all.firstOrNull { it["iso_3166_1"]?.jsonPrimitive?.contentOrNull == country } ?: return null
            if (kind == "tv") return r["rating"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
            // A film's dates by kind of release: the cinema one first (3), then any.
            val dates = r["release_dates"]?.jsonArray.orEmpty().mapNotNull { it as? JsonObject }
                .sortedBy { if (it["type"]?.jsonPrimitive?.intOrNull == 3) 0 else 1 }
            return dates.firstNotNullOfOrNull { it["certification"]?.jsonPrimitive?.contentOrNull?.trim()?.takeIf { c -> c.isNotBlank() } }
        }
        return of(region) ?: of("US")
    }

    /** A title's videos alone, for a card's trailer where the title's own meta carries none. */
    suspend fun videos(key: String, meta: Meta): List<Clip> {
        val (kind, id) = find(key, meta)?.split(':') ?: return emptyList()
        return clips(json(key, "$kind/$id/videos"))
    }

    /** A title from one of TMDB's lists, as a card that opens its page; `kind` is "movie" or "tv". */
    private fun titleMeta(e: JsonElement, kind: String): Meta? {
        val r = e as? JsonObject ?: return null
        fun s(k: String) = r[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
        val rid = s("id") ?: return null
        val vote = r["vote_average"]?.jsonPrimitive?.contentOrNull?.toDoubleOrNull() ?: 0.0
        return Meta(
            id = "tmdb:$kind:$rid",
            type = if (kind == "movie") "movie" else "series",
            name = s("title") ?: s("name") ?: return null,
            poster = s("poster_path")?.let { "$IMG/w342$it" },
            background = s("backdrop_path")?.let { "$IMG/w780$it" },
            description = s("overview"),
            releaseInfo = (s("release_date") ?: s("first_air_date"))?.take(4),
            imdbRating = if (vote > 0) "%.1f".format(java.util.Locale.US, vote) else null,
        )
    }

    /** One page of a TMDB list (`trending/movie/week`, `discover/movie`, …), posterless titles left out. */
    suspend fun list(key: String, path: String, kind: String, query: String = "", keep: (JsonObject) -> Boolean = { true }): List<Meta>? =
        json(key, path, query)?.get("results")?.jsonArray?.filter { it is JsonObject && keep(it) }
            ?.mapNotNull { titleMeta(it, kind) }?.filter { it.poster != null }

    /** Films and series for these words, the closest first: the first twelve with a poster. `term` is ready for an address. */
    suspend fun search(key: String, term: String): List<Meta>? =
        json(key, "search/multi", "&query=$term&include_adult=false")?.get("results")?.jsonArray?.mapNotNull { e ->
            val kind = (e as? JsonObject)?.get("media_type")?.jsonPrimitive?.contentOrNull
            if (kind == "movie" || kind == "tv") titleMeta(e, kind)?.takeIf { it.poster != null } else null
        }?.take(12)

    private val collections = java.util.concurrent.ConcurrentHashMap<Long, TmdbCollection>()

    /** A collection and its films in release order (tmdb-collection.ts); only an answer is kept. */
    suspend fun collection(key: String, id: Long): TmdbCollection? {
        collections[id]?.let { return it }
        val raw = json(key, "collection/$id") ?: return null
        fun s(k: String) = raw[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
        val parts = raw["parts"]?.jsonArray.orEmpty().mapNotNull { e ->
            val date = (e as? JsonObject)?.get("release_date")?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
            titleMeta(e, "movie")?.let { it to (date ?: "zzz") }
        }.sortedBy { it.second }.map { it.first }
        return TmdbCollection(
            id, s("name") ?: "", s("overview"),
            s("poster_path")?.let { "$IMG/w342$it" }, s("backdrop_path")?.let { "$IMG/w1280$it" }, parts,
        ).also { collections[id] = it }
    }

    private val people = java.util.concurrent.ConcurrentHashMap<Long, Person>()

    /**
     * A person and their work, as the Mac's person page (tmdb-people.ts, person-utils.ts):
     * Known For first, then films, shows and the crew work. Cameos, archive footage and
     * playing themselves are left out of the acting rows; each title shows once a row.
     */
    suspend fun person(key: String, id: Long): Person? {
        people[id]?.let { return it }
        val raw = json(key, "person/$id", "&append_to_response=combined_credits") ?: return null
        fun s(o: JsonObject, k: String) = o[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
        fun d(o: JsonObject, k: String) = o[k]?.jsonPrimitive?.contentOrNull?.toDoubleOrNull() ?: 0.0
        class Credit(val o: JsonObject, val meta: Meta, val tv: Boolean) {
            val votes = d(o, "vote_count"); val popularity = d(o, "popularity")
            val order = o["order"]?.jsonPrimitive?.intOrNull ?: 99
            val episodes = o["episode_count"]?.jsonPrimitive?.intOrNull ?: 0
            val character = s(o, "character").orEmpty(); val job = s(o, "job").orEmpty()
        }
        fun credits(list: String) = raw["combined_credits"]?.jsonObject?.get(list)?.jsonArray.orEmpty().mapNotNull { e ->
            val o = e as? JsonObject ?: return@mapNotNull null
            val kind = s(o, "media_type")?.takeIf { it == "movie" || it == "tv" } ?: return@mapNotNull null
            val rid = s(o, "id") ?: return@mapNotNull null
            val poster = s(o, "poster_path") ?: return@mapNotNull null
            val vote = d(o, "vote_average")
            Credit(o, Meta(
                id = "tmdb:$kind:$rid", type = if (kind == "movie") "movie" else "series",
                name = s(o, "title") ?: s(o, "name") ?: return@mapNotNull null,
                poster = "$IMG/w342$poster", background = s(o, "backdrop_path")?.let { "$IMG/w780$it" },
                description = s(o, "overview"), releaseInfo = (s(o, "release_date") ?: s(o, "first_air_date"))?.take(4),
                imdbRating = if (vote > 0) "%.1f".format(java.util.Locale.US, vote) else null,
            ), kind == "tv")
        }
        val cast = credits("cast").filter { !cameo(it.character, it.tv, it.episodes) }
        val crew = credits("crew")
        fun Credit.notable(): Double = if (!tv) votes * (if (order < 5) 1.25 else 1.0)
            else if (episodes < 3) votes * 0.25
            else votes * minOf(4.5, 1 + kotlin.math.log2(episodes / 2.0)) * (if (order < 5) 1.4 else 1.0)
        fun List<Credit>.titles() = sortedByDescending { it.popularity }.distinctBy { it.meta.id }.map { it.meta }
        val department = s(raw, "known_for_department")
        val acting = department == null || department == "Acting"
        val pool = if (acting) cast else crew.filter { s(it.o, "department") == department }
        val known = pool.sortedByDescending { it.notable() }.distinctBy { it.meta.id }.take(12).map { it.meta }
        fun jobs(vararg names: String) = crew.filter { it.job in names }.titles()
        val rows = listOf(
            Row("Known for", known),
            Row("Films", cast.filter { !it.tv }.titles()),
            Row("Shows", cast.filter { it.tv }.titles()),
            Row("Directing", jobs("Director")),
            Row("Writing", jobs("Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story")),
            Row("Producing", jobs("Producer", "Executive Producer")),
        ).filter { it.items.isNotEmpty() }
        return Person(
            name = s(raw, "name") ?: return null,
            photo = s(raw, "profile_path")?.let { "$IMG/h632$it" },
            department = department, born = s(raw, "birthday"), died = s(raw, "deathday"),
            place = s(raw, "place_of_birth"), bio = s(raw, "biography"), rows = rows,
        ).also { people[id] = it }
    }

    /** The Mac's isCameoOrGuest: uncredited, archive footage, or playing themselves (unless a long-running show). */
    internal fun cameo(character: String, tv: Boolean, episodes: Int): Boolean {
        val c = character.lowercase()
        if ("(uncredited)" in c || "archive footage" in c || "archival footage" in c) return true
        val self = Regex("^(self|himself|herself|themselves)\\b").containsMatchIn(c.trim())
        return self && !(tv && episodes >= 8)
    }

    /** The IMDb id of a `tmdb:movie:N` / `tmdb:tv:N` title, so Cinemeta can serve its page. */
    suspend fun imdbId(key: String, id: String): String? {
        val (kind, n) = Regex("^tmdb:(movie|tv):(\\d+)$").find(id)?.destructured ?: return null
        return json(key, "$kind/$n/external_ids")?.get("imdb_id")?.jsonPrimitive?.contentOrNull?.takeIf { it.startsWith("tt") }
    }

    /** Whether TMDB has all of a show's episodes in its first season; null where it can't be asked. */
    suspend fun oneSeason(key: String, show: Long): Boolean? {
        val all = json(key, "tv/$show")?.get("seasons").arr() ?: return null
        val real = all.mapNotNull { it.obj() }.filter { (it.int("season_number") ?: 0) > 0 && (it.int("episode_count") ?: 0) > 0 }
        return real.size == 1 && real[0].int("season_number") == 1
    }
}

@Serializable
data class TrailerStream(val ytId: String = "", val title: String? = null)

data class Stream(
    val name: String,
    val detail: String,
    val url: String?,
    val infoHash: String?,
    val addon: String,
    /** The addon's mark for streams of one release across episodes (Stremio's behaviorHints.bingeGroup). */
    val bingeGroup: String? = null,
    /** Subtitles the addon sends with the stream (Stremio's stream `subtitles`). */
    val subtitles: List<AddonSubtitle> = emptyList(),
) {
    val playable: Boolean get() = url != null
    /** How well this stream suits this TV: what it can decode and show, then resolution. Higher is better. */
    fun score(p: DeviceProfile): Int {
        val t = "$name $detail".lowercase()
        fun has(vararg k: String) = k.any { it in t }
        val height = when {
            has("2160", "4k", "uhd") -> 2160
            has("1080") -> 1080
            has("720") -> 720
            else -> 480
        }
        var score = when (height) { 2160 -> 60; 1080 -> 50; 720 -> 30; else -> 10 }
        if (height > p.targetHeight) score -= 45
        val hevc = has("x265", "hevc", "h265", "h.265")
        val av1 = has("av1")
        val ten = has("10bit", "10-bit", "hi10")
        val dv = has("dolby vision", "dovi") || DV_WORD.containsMatchIn(t)
        val hdr = has("hdr")
        if (hevc && !p.hevc) score -= 40
        if (av1 && !p.av1) score -= 40
        if ((ten || hdr || dv) && hevc && !p.hevc10) score -= 25
        // The Lite tier is a class of box whose 10-bit path shows blocks even when it claims support.
        if (ten && p.tier == Tier.LITE) score -= 12
        if (dv) score += if (p.dolbyVision && p.displayDolbyVision) 6 else -10
        else if (hdr) score += if (p.displayHdr10) 5 else -8
        if (has("x264", "h264", "avc", "h.264") && !hevc) score += 3
        if (has("atmos", "ddp", "eac3", "e-ac3", "dd+")) score += if (p.passthroughEac3) 3 else 0
        if (has("remux")) score += if (p.tier == Tier.PREMIUM) 2 else -5
        return score
    }
}

private val DV_WORD = Regex("\\bdv\\b")

/**
 * Playable streams first, then by [Stream.score], each scored once; ties keep the addons' order.
 * Then this TV's [choice] (SourcePrefs.kt): its quality first, and what it can't play left out.
 */
internal fun ranked(streams: List<Stream>, device: DeviceProfile, choice: SourceChoice = SourceChoice()): List<Stream> =
    streams.map { it to it.score(device) }
        .sortedWith(compareByDescending<Pair<Stream, Int>> { it.first.playable }.thenByDescending { it.second })
        .map { it.first }
        .let { applyChoice(it, choice, device) }

/** A subtitle file an addon offers: Stremio's `{ id, url, lang }`, `lang` most often ISO 639-2 ("eng"). */
data class AddonSubtitle(val id: String, val url: String, val lang: String, val addon: String)

private fun subtitlesIn(list: JsonElement?, addon: String): List<AddonSubtitle> =
    (list as? JsonArray).orEmpty().mapNotNull { el ->
        val o = el as? JsonObject ?: return@mapNotNull null
        val url = o["url"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
        AddonSubtitle(
            id = o["id"]?.jsonPrimitive?.contentOrNull ?: url,
            url = url,
            lang = o["lang"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            addon = addon,
        )
    }

/**
 * One of an addon's catalogs. `browsable`: it opens with no extra it insists on (a search or a
 * list of ids), so it can be a row. `genres`: the genre filter it takes, if any. `searchable`:
 * it can be asked for words.
 */
data class Catalog(val type: String, val id: String, val name: String, val genres: List<String>, val browsable: Boolean, val searchable: Boolean = false)

data class Addon(val base: String, val name: String, internal val resources: List<Resource>, val catalogs: List<Catalog> = emptyList()) {
    data class Resource(val name: String, val types: List<String>?, val prefixes: List<String>?)

    fun has(resource: String): Boolean = resources.any { it.name == resource }

    /** An addon that names no kind of id takes any. */
    fun serves(resource: String, type: String, id: String): Boolean = resources.any { r ->
        r.name == resource &&
            (r.types == null || type in r.types) &&
            (r.prefixes.isNullOrEmpty() || r.prefixes.any { id.startsWith(it) })
    }
}

/** An addon's address without its manifest. What follows a "?" stays: it can be the addon's sign-in. */
fun addonBase(transportUrl: String): String {
    val url = transportUrl.trim().substringBefore('#')
    val path = url.substringBefore('?')
    val front = path.trimEnd('/').let { if (it.endsWith("/manifest.json", ignoreCase = true)) it.dropLast("/manifest.json".length) else it }.trimEnd('/')
    return front + url.drop(path.length)
}

/** Far more than any addon says at once, and far less than would fill the memory. */
private const val ADDON_MOST = 32L * 1024 * 1024

/** One of the paths of the addon at `base`, before its query. */
internal fun addonUrl(base: String, path: String): String {
    val front = base.substringBefore('?')
    return "$front/$path${base.drop(front.length)}"
}

/** A library as Stremio had it; `mark` stays the same as long as nothing in it changes. */
class LibraryRead(val items: List<LibItem>, val mark: String)

object Stremio {
    private const val API = "https://api.strem.io/api"
    const val CINEMETA = "https://v3-cinemeta.strem.io"

    private suspend fun call(path: String, body: JsonObject): JsonElement = withContext(Dispatchers.Default) {
        val text = Net.post("$API/$path", body.toString())
        val obj = Parser.parseToJsonElement(text).jsonObject
        val error = obj["error"]
        if (error != null && error !is JsonNull) {
            throw StremioRefused(((error as? JsonObject)?.get("message") as? JsonPrimitive)?.contentOrNull.orEmpty())
        }
        obj["result"] ?: JsonNull
    }

    /** The key and, for sealing into a profile's vault, the account it belongs to (the Mac needs both). */
    suspend fun login(email: String, password: String): StremioLogin {
        val r = call("login", buildJsonObject {
            put("email", email)
            put("password", password)
            put("facebook", false)
        }).jsonObject
        return StremioLogin(r["authKey"]!!.jsonPrimitive.content, r["user"] as? JsonObject)
    }

    /** The account a key belongs to, as `login` gives it; null when the key no longer works. */
    suspend fun user(authKey: String): JsonObject? =
        runCatching { call("getUser", buildJsonObject { put("authKey", authKey) }) as? JsonObject }.getOrNull()

    suspend fun library(authKey: String): List<LibItem> = library(authKey, null)!!.items

    /** The library, or null when nothing in it changed since the one whose [LibraryRead.mark] is `seen`: that takes one short answer. */
    suspend fun library(authKey: String, seen: String?): LibraryRead? = withContext(Dispatchers.Default) {
        // Each title's id and when it last changed.
        val stamps = call("datastoreMeta", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
        }).jsonArray
        val mark = "${stamps.size}:${stamps.toSet().hashCode()}"
        if (mark == seen) return@withContext null
        val ids = stamps.mapNotNull { s -> ((s as? JsonArray)?.firstOrNull() as? JsonPrimitive)?.contentOrNull }
        LibraryRead(if (ids.isEmpty()) emptyList() else items(authKey, ids), mark)
    }

    private suspend fun items(authKey: String, ids: List<String>): List<LibItem> {
        val items = call("datastoreGet", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("ids", JsonArray(ids.map { JsonPrimitive(it) }))
            put("all", true)
        }).jsonArray
        return items.mapNotNull(::libItemOf)
    }

    /**
     * Saves where playback stopped, with the Mac's rules (use-stremio-sync.ts, after
     * stremio-core): past 70% the video counts as watched once (timesWatched, flaggedWatched)
     * and a series episode is ticked in the item's watched field when `videos` is the series'
     * episode list. Edits the stored library item when there is one, so fields this app does
     * not model survive, and keeps its library membership: playing a title never adds it.
     * With a watched `point` chosen, that is the one mark for both watched and finished.
     * `t` is when it stopped; sent `again`, it gives way to what the item has been given since,
     * and to itself, where the first try got there and only its answer was lost.
     */
    suspend fun saveProgress(authKey: String, type: String, id: String, name: String, poster: String?, videoId: String, offsetMs: Long, durationMs: Long, videos: List<Video>?, point: Double?, t: Long = System.currentTimeMillis(), again: Boolean = false) {
        val now = isoOf(t)
        val existing = call("datastoreGet", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("ids", JsonArray(listOf(JsonPrimitive(id))))
            put("all", false)
        }).jsonArray.firstOrNull()?.jsonObject
        if (again && isoMs((existing?.get("_mtime") as? JsonPrimitive)?.contentOrNull.orEmpty()) / 1_000 >= t / 1_000) return
        val old = existing?.get("state") as? JsonObject ?: JsonObject(emptyMap())
        fun num(k: String) = (old[k] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.toLong() ?: 0L
        val ratio = if (durationMs > 0) offsetMs.toDouble() / durationMs else 0.0
        val series = type != "movie"
        val prevVideo = (old["video_id"] as? JsonPrimitive)?.contentOrNull
        val videoChanged = prevVideo != null && prevVideo != videoId
        val nowFlagged = countsAsWatched(offsetMs, durationMs, point)
        val meaningfulResume = offsetMs >= REWATCH_RESUME_MS && ratio < (point ?: CW_WATCHED_RATIO)
        val prevFlagged = if (videoChanged || meaningfulResume) 0L else num("flaggedWatched")
        val timesWatched = if (nowFlagged && prevFlagged == 0L) num("timesWatched") + 1 else num("timesWatched")
        val watched = (old["watched"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
        // Anime ids keep their marks off the cloud, as on the Mac.
        val ticked = if (nowFlagged && series && id.startsWith("tt") && !videos.isNullOrEmpty()) WatchedBits.withWatched(watched, videos, videoId) else null
        val state = JsonObject(BLANK_STATE + old + mapOf(
            "lastWatched" to JsonPrimitive(now),
            "timeOffset" to JsonPrimitive(if (positionFinished(offsetMs, durationMs, point)) 0 else offsetMs),
            "duration" to JsonPrimitive(durationMs),
            "video_id" to JsonPrimitive(videoId),
            "timeWatched" to JsonPrimitive(offsetMs),
            "overallTimeWatched" to JsonPrimitive(num("overallTimeWatched") + if (videoChanged) num("timeWatched") else 0L),
            "timesWatched" to JsonPrimitive(timesWatched),
            "flaggedWatched" to JsonPrimitive(if (nowFlagged) 1L else prevFlagged),
            "watched" to (ticked ?: watched)?.let { JsonPrimitive(it) }.let { it ?: JsonNull },
        ))
        // A title outside the library is kept as removed + temp, which Continue Watching still
        // shows; one that was never finished stays out of the library (the Mac's rule).
        var removed = (existing?.get("removed") as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull() ?: true
        var temp = (existing?.get("temp") as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull() ?: true
        if (temp && timesWatched == 0L) removed = true
        if (removed) temp = true
        val item = if (existing != null) JsonObject(existing + mapOf(
            "removed" to JsonPrimitive(removed), "temp" to JsonPrimitive(temp), "_mtime" to JsonPrimitive(now), "state" to state,
        )) else buildJsonObject {
            put("_id", id); put("name", name); put("type", if (series) "series" else "movie")
            put("poster", poster?.let { JsonPrimitive(it) } ?: JsonNull)
            put("posterShape", "poster"); put("removed", removed); put("temp", temp)
            put("_ctime", now); put("_mtime", now)
            put("state", state)
            put("behaviorHints", JsonObject(mapOf("defaultVideoId" to JsonNull, "featuredVideoId" to JsonNull, "hasScheduledVideos" to JsonPrimitive(false))))
        }
        call("datastorePut", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("changes", JsonArray(listOf(item)))
        })
    }

    /**
     * Puts a title in the library or takes it out, as the Mac's watchlist does
     * (`saveStremioBookmark` / `removeStremioBookmark`): a stored item keeps its progress and
     * history; taken out, it is kept as removed + temp, like a title watched without saving it.
     */
    suspend fun setInLibrary(authKey: String, id: String, type: String, name: String, poster: String?, on: Boolean) {
        val now = java.time.Instant.now().toString()
        val existing = call("datastoreGet", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("ids", JsonArray(listOf(JsonPrimitive(id))))
            put("all", false)
        }).jsonArray.firstOrNull()?.jsonObject
        val item = when {
            existing != null -> {
                val removed = (existing["removed"] as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull() ?: false
                if (!on && removed) return
                JsonObject(existing + mapOf(
                    "removed" to JsonPrimitive(!on), "temp" to JsonPrimitive(!on), "_mtime" to JsonPrimitive(now),
                ))
            }
            !on -> return
            else -> buildJsonObject {
                put("_id", id); put("name", name); put("type", if (type == "movie") "movie" else "series")
                put("poster", poster?.let { JsonPrimitive(it) } ?: JsonNull)
                put("posterShape", "poster"); put("removed", false); put("temp", false)
                put("_ctime", now); put("_mtime", now)
                put("state", JsonObject(BLANK_STATE))
                put("behaviorHints", JsonObject(mapOf("defaultVideoId" to JsonNull, "featuredVideoId" to JsonNull, "hasScheduledVideos" to JsonPrimitive(false))))
            }
        }
        call("datastorePut", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("changes", JsonArray(listOf(item)))
        })
    }

    /**
     * Edits a title's stored library item: `change` gets its state and gives the fields to set.
     * A title not stored yet is kept as removed + temp, so marking it doesn't put it in the
     * library (the Mac's putWithState). Nothing is written when `change` gives null.
     */
    private suspend fun editState(
        authKey: String, id: String, type: String, name: String, poster: String?, create: Boolean,
        change: (JsonObject) -> Map<String, JsonElement>?,
    ) {
        val now = java.time.Instant.now().toString()
        val existing = call("datastoreGet", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("ids", JsonArray(listOf(JsonPrimitive(id))))
            put("all", false)
        }).jsonArray.firstOrNull()?.jsonObject
        if (existing == null && !create) return
        val old = JsonObject(BLANK_STATE + ((existing?.get("state") as? JsonObject) ?: JsonObject(emptyMap())))
        val set = change(old) ?: return
        val state = JsonObject(old + set)
        val item = if (existing != null) JsonObject(existing + mapOf("_mtime" to JsonPrimitive(now), "state" to state))
        else buildJsonObject {
            put("_id", id); put("name", name); put("type", if (type == "movie") "movie" else "series")
            put("poster", poster?.let { JsonPrimitive(it) } ?: JsonNull)
            put("posterShape", "poster"); put("removed", true); put("temp", true)
            put("_ctime", now); put("_mtime", now)
            put("state", state)
            put("behaviorHints", JsonObject(mapOf("defaultVideoId" to JsonNull, "featuredVideoId" to JsonNull, "hasScheduledVideos" to JsonPrimitive(false))))
        }
        call("datastorePut", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("changes", JsonArray(listOf(item)))
        })
    }

    /** Off Continue Watching, as the Mac's dismissal does for the cloud: the place is forgotten, the history kept. */
    suspend fun clearProgress(authKey: String, id: String) =
        editState(authKey, id, "", "", null, create = false) { mapOf("timeOffset" to JsonPrimitive(0)) }

    /** Forgets what was watched of a title, and leaves it in the library or out of it as it was (stremio-history.ts). */
    suspend fun clearHistory(authKey: String, id: String) {
        val item = call("datastoreGet", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("ids", JsonArray(listOf(JsonPrimitive(id))))
            put("all", false)
        }).jsonArray.firstOrNull()?.jsonObject ?: return
        val state = item["state"] as? JsonObject ?: return
        val none = listOf("timeOffset", "timeWatched", "overallTimeWatched", "flaggedWatched", "timesWatched").associateWith { JsonPrimitive(0) }
        val cleared = JsonObject(state - setOf("lastWatched", "video_id", "season", "episode") + none + mapOf("watched" to JsonPrimitive("")))
        call("datastorePut", buildJsonObject {
            put("authKey", authKey)
            put("collection", "libraryItem")
            put("changes", JsonArray(listOf(JsonObject(item + mapOf(
                "state" to cleared, "manualWatched" to JsonPrimitive(false), "_mtime" to JsonPrimitive(java.time.Instant.now().toString()),
            )))))
        })
    }

    /**
     * A film watched or not (markMovieWatchedStremio). Marked watched, its place is forgotten
     * too: a card built from saved progress alone would otherwise stay on Continue Watching.
     */
    suspend fun setMovieWatched(authKey: String, id: String, name: String, poster: String?, on: Boolean) =
        editState(authKey, id, "movie", name, poster, create = on) { old ->
            val times = (old["timesWatched"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.toLong() ?: 0L
            buildMap {
                put("flaggedWatched", JsonPrimitive(if (on) 1 else 0))
                put("timesWatched", JsonPrimitive(if (on) maxOf(1L, times) else 0L))
                if (on) put("timeOffset", JsonPrimitive(0))
            }
        }

    /**
     * Episodes ticked or unticked in the series' watched field (setEpisodesWatchedStremio), in one write.
     * The tick is not written when the stored field can't be lined up with `videos`. Ticked, an
     * episode the saved place belongs to forgets it, so its card leaves Continue Watching.
     */
    suspend fun setEpisodesWatched(authKey: String, id: String, name: String, poster: String?, videos: List<Video>, episodes: Collection<Pair<Int, Int>>, on: Boolean) =
        editState(authKey, id, "series", name, poster, create = on) { old ->
            val set = mutableMapOf<String, JsonElement>()
            val field = (old["watched"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
            WatchedBits.decode(field, videos, strict = true)?.toMutableSet()?.let { keys ->
                var changed = false
                for ((s, e) in episodes) if (if (on) keys.add("$s:$e") else keys.remove("$s:$e")) changed = true
                if (changed) WatchedBits.encode(keys, videos)?.let { set["watched"] = JsonPrimitive(it) }
            }
            val savedVideo = (old["video_id"] as? JsonPrimitive)?.contentOrNull
            if (on && seasonEpisode(id, savedVideo) in episodes &&
                ((old["timeOffset"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull() ?: 0.0) > 0
            ) set["timeOffset"] = JsonPrimitive(0)
            set.takeIf { it.isNotEmpty() }
        }

    /** A replay restarts the count (stremio-core constants.rs). */
    private const val REWATCH_RESUME_MS = 45_000L

    private val BLANK_STATE: Map<String, JsonElement> = mapOf(
        "lastWatched" to JsonNull, "timeWatched" to JsonPrimitive(0), "timeOffset" to JsonPrimitive(0),
        "overallTimeWatched" to JsonPrimitive(0), "timesWatched" to JsonPrimitive(0), "flaggedWatched" to JsonPrimitive(0),
        "duration" to JsonPrimitive(0), "video_id" to JsonNull, "watched" to JsonNull, "lastVidReleased" to JsonNull, "noNotif" to JsonPrimitive(false),
    )

    /** The account's addon collection as Stremio keeps it: in order, each descriptor whole. */
    suspend fun addonCollection(authKey: String): List<JsonObject> =
        call("addonCollectionGet", buildJsonObject {
            put("authKey", authKey)
            put("update", true)
        }).jsonObject["addons"]?.jsonArray.orEmpty().mapNotNull { it as? JsonObject }

    /**
     * Writes the whole collection back, as stremio-core's AddonCollectionSet does; its order is the
     * order addons are asked in. Never empty: Stremio would take that as every addon removed.
     */
    suspend fun addonCollectionSet(authKey: String, addons: List<JsonObject>) {
        require(addons.isNotEmpty()) { "an empty addon collection" }
        call("addonCollectionSet", buildJsonObject {
            put("type", "AddonCollectionSet")
            put("authKey", authKey)
            put("addons", JsonArray(addons))
        })
    }

    suspend fun addons(authKey: String): List<Addon> = addonCollection(authKey).mapNotNull(::addonOf)

    /** An installed addon as the app asks it for titles, sources and subtitles; null when its descriptor can't be read. */
    fun addonOf(o: JsonObject): Addon? = runCatching {
        val url = o["transportUrl"]!!.jsonPrimitive.content
        val m = o["manifest"]!!.jsonObject
        val topTypes = m["types"]?.jsonArray?.map { it.jsonPrimitive.content }
        val topPrefixes = m["idPrefixes"]?.jsonArray?.map { it.jsonPrimitive.content }
        val resources = m["resources"]!!.jsonArray.map { r ->
            if (r is JsonPrimitive) {
                Addon.Resource(r.content, topTypes, topPrefixes)
            } else {
                val ro = r.jsonObject
                Addon.Resource(
                    ro["name"]!!.jsonPrimitive.content,
                    ro["types"]?.jsonArray?.map { it.jsonPrimitive.content } ?: topTypes,
                    ro["idPrefixes"]?.jsonArray?.map { it.jsonPrimitive.content } ?: topPrefixes,
                )
            }
        }
        val catalogs = m["catalogs"]?.jsonArray.orEmpty().mapNotNull { c ->
            runCatching {
                val co = c.jsonObject
                val extra = co["extra"]?.jsonArray.orEmpty().map { it.jsonObject }
                val required = extra.filter { it["isRequired"]?.jsonPrimitive?.booleanOrNull == true }.map { it["name"]?.jsonPrimitive?.contentOrNull } +
                    co["extraRequired"]?.jsonArray.orEmpty().map { it.jsonPrimitive.contentOrNull }
                val genre = extra.firstOrNull { it["name"]?.jsonPrimitive?.contentOrNull == "genre" }
                Catalog(
                    type = co["type"]!!.jsonPrimitive.content, id = co["id"]!!.jsonPrimitive.content,
                    name = co["name"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                    genres = genre?.get("options")?.jsonArray.orEmpty().mapNotNull { it.jsonPrimitive.contentOrNull },
                    browsable = required.isEmpty(),
                    searchable = extra.any { it["name"]?.jsonPrimitive?.contentOrNull == "search" } ||
                        (co["extraSupported"] as? JsonArray).orEmpty().any { (it as? JsonPrimitive)?.contentOrNull == "search" },
                )
            }.getOrNull()
        }
        Addon(addonBase(url), m["name"]?.jsonPrimitive?.contentOrNull ?: "Addon", resources, catalogs)
    }.getOrNull()

    /** A catalog's path with its extras, as addons expect them ("top/genre=Sci-Fi&skip=50"). */
    fun catalogPath(id: String, genre: String? = null, skip: Int = 0): String {
        val extras = listOfNotNull(
            genre?.let { "genre=" + java.net.URLEncoder.encode(it, "UTF-8").replace("+", "%20") },
            skip.takeIf { it > 0 }?.let { "skip=$it" },
        )
        return if (extras.isEmpty()) id else "$id/" + extras.joinToString("&")
    }

    suspend fun catalog(base: String, type: String, id: String): List<Meta> = withContext(Dispatchers.Default) {
        metasOf(document(addonUrl(base, "catalog/$type/$id.json")), type, originOf(base))
    }

    /** One of the lists Harbor asks for by itself ("top", "top/genre=Drama&skip=50"): its own service's, else Cinemeta's. */
    suspend fun titles(type: String, id: String): List<Meta> = withContext(Dispatchers.Default) {
        metasOf(TitleService.shared.ask("catalog/$type/$id.json", cinemeta = ::document), type, null)
    }

    /**
     * IMDb's score of one card. A page of cards asks once for each, and what the service can answer in a day is
     * shared with signing in and syncing: Cinemeta comes first here.
     */
    suspend fun cardScore(type: String, imdb: String): Double? = withContext(Dispatchers.Default) {
        metaOf(TitleService.shared.ask("meta/$type/$imdb.json", TitleService.First.Cinemeta, cinemeta = ::document)["meta"])?.imdbRating?.toDoubleOrNull()?.takeIf { it > 0 }
    }

    private suspend fun document(url: String): JsonObject = Parser.parseToJsonElement(Net.get(url, ADDON_MOST)).jsonObject

    private fun metasOf(said: JsonObject, type: String, origin: String?): List<Meta> =
        (said["metas"] as? JsonArray).orEmpty().mapNotNull(::metaOf).map { it.copy(type = it.type.ifEmpty { type }, origin = origin) }

    private fun originOf(base: String): String? = app.harbor.core.picker.Addon.origin(base)

    /** Meta from the addons that serve this id (TMDB-style library ids), then Harbor's own ([TitleService]). Throws [NoDetails] when all answered and none has it. */
    // A long series' page is hundreds of episodes: never decoded on the thread that draws.
    suspend fun meta(addons: List<Addon>, type: String, id: String, name: String, strict: Boolean = false, cinemeta: Boolean? = null): Meta = withContext(Dispatchers.Default) {
        val bases = metaBases(addons, type, id, strict, cinemeta)
        var unreached: Throwable? = null
        for (base in bases) {
            try {
                // Some addons answer an empty page for a title they don't know: the next one may.
                val path = "meta/$type/$id.json"
                val said = if (base == CINEMETA && !strict) TitleService.shared.ask(path, cinemeta = ::document) else document(addonUrl(base, path))
                val m = metaOf(said["meta"])?.takeIf { it.id.isNotEmpty() || it.name.isNotEmpty() }
                    ?: throw NoDetails()
                return@withContext m.copy(id = m.id.ifEmpty { id }, type = m.type.ifEmpty { type }, origin = originOf(base))
            } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { if (!saysNo(e)) unreached = e }
        }
        // Library ids like tmdb:movie:123 that no addon serves: find the same title by name.
        if (!strict && id.startsWith("tmdb:") && name.isNotBlank()) {
            val q = java.net.URLEncoder.encode(name, "UTF-8").replace("+", "%20")
            val hit = runCatching { titles(type, "top/search=$q") }.getOrElse { if (!saysNo(it)) unreached = it; emptyList() }.firstOrNull { it.name.equals(name, ignoreCase = true) }
            if (hit != null) return@withContext meta(emptyList(), type, hit.id, "")
        }
        throw unreached ?: NoDetails()
    }

    /**
     * Who is asked about a title, in order. [strict] is only what is installed. [cinemeta] is where the
     * profile wants that one asked (`cinemetaEnabled`): ahead of the others, or after them all.
     */
    internal fun metaBases(addons: List<Addon>, type: String, id: String, strict: Boolean = false, cinemeta: Boolean? = null): List<String> {
        val installed = addons.filter { it.serves("meta", type, id) }.map { it.base }
        if (cinemeta != null && !strict && id.startsWith("tt")) {
            val others = installed.filter { it != CINEMETA }
            return if (cinemeta) listOf(CINEMETA) + others else others + CINEMETA
        }
        if (strict) return installed
        // A Kitsu id with no anime addon installed still has its page: anime-kitsu serves it.
        return installed + listOfNotNull(Anime.KITSU_META.takeIf { id.startsWith("kitsu:") }) + CINEMETA
    }

    /** An answer that the title isn't there, rather than none. */
    internal fun saysNo(e: Throwable): Boolean = e is NoDetails || (e is HttpError && e.code in 400..499 && e.code != 408 && e.code != 429)

    /** Streams from every installed addon that serves this title, best first, once all have answered. */
    suspend fun streams(addons: List<Addon>, type: String, id: String, device: DeviceProfile, choice: SourceChoice = SourceChoice()): List<Stream> =
        finding(addons, type, id, device, choice).last().list

    /**
     * The same as they come: a list with each addon that answers, ranked anew, down to the one where nobody is
     * waited for. An addon that can't be reached counts as one with nothing.
     */
    fun finding(addons: List<Addon>, type: String, id: String, device: DeviceProfile, choice: SourceChoice = SourceChoice()): Flow<FoundStreams> = channelFlow {
        val asked = addons.filter { it.serves("stream", type, id) }
        if (asked.isEmpty()) return@channelFlow send(FoundStreams())
        val answers = Channel<Pair<Int, List<Stream>>>(Channel.UNLIMITED)
        asked.forEachIndexed { i, addon -> launch { answers.send(i to runCatching { streamsOf(addon, type, id) }.getOrDefault(emptyList())) } }
        // In the addons' order, whoever is first: ties in the ranking keep it.
        val said = arrayOfNulls<List<Stream>>(asked.size)
        while (said.any { it == null }) {
            var next: Pair<Int, List<Stream>>? = answers.receive()
            // Those that came together are ranked together.
            while (next != null) { said[next.first] = next.second; next = answers.tryReceive().getOrNull() }
            send(FoundStreams(ranked(said.flatMap { it.orEmpty() }, device, choice), asked.filterIndexed { i, _ -> said[i] == null }.map { it.name }))
        }
    }.flowOn(Dispatchers.Default) // A popular episode has hundreds of streams to read and rank.

    private suspend fun streamsOf(addon: Addon, type: String, id: String): List<Stream> =
        Parser.parseToJsonElement(Net.get(addonUrl(addon.base, "stream/$type/$id.json"), ADDON_MOST))
            .jsonObject["streams"]!!.jsonArray.mapNotNull { it as? JsonObject }.map { o ->
                Stream(
                    name = (o.text("name") ?: addon.name).replace("\n", " "),
                    detail = (o.text("title") ?: o.text("description")).orEmpty().replace("\n", " · "),
                    url = o.text("url"),
                    infoHash = o.text("infoHash"),
                    addon = addon.name,
                    bingeGroup = (o["behaviorHints"] as? JsonObject)?.text("bingeGroup"),
                    subtitles = subtitlesIn(o["subtitles"], addon.name),
                )
            }

    /** Subtitles from every installed addon that serves them for this title or episode. */
    suspend fun subtitles(addons: List<Addon>, type: String, id: String): List<AddonSubtitle> = coroutineScope {
        addons.filter { it.serves("subtitles", type, id) }.map { addon ->
            async {
                runCatching {
                    subtitlesIn(Parser.parseToJsonElement(Net.get(addonUrl(addon.base, "subtitles/$type/$id.json"), ADDON_MOST)).jsonObject["subtitles"], addon.name)
                }.onFailure { android.util.Log.w("HarborTV", "subtitles from ${addon.name}: ${it.forLog()}") }.getOrDefault(emptyList())
            }
        }.awaitAll().flatten().distinctBy { it.url }
    }
}

private fun isoFormat(pattern: String) =
    java.text.SimpleDateFormat(pattern, java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }

/** 0 when it isn't a time. Read for every episode of every show followed, so without making a format each time. */
fun isoMs(s: String): Long = runCatching { java.time.Instant.parse(s).toEpochMilli() }.getOrDefault(0L)

fun isoOf(ms: Long): String = isoFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").format(java.util.Date(ms))

data class StremioLogin(val authKey: String, val user: JsonObject?)
