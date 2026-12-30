package app.harbor.core.picker

import app.harbor.core.streams.AnimeCore
import app.harbor.core.streams.StreamEpisode
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.content
import app.harbor.core.streams.double
import app.harbor.core.streams.int
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.text
import app.harbor.tv.Anime
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.io.IOException
import java.text.Normalizer
import java.util.Locale

/**
 * Which anime entry a show's episode is in, for a show opened by its IMDb or TMDB number: anime addons know the
 * entries, each counted from 1 (anime-identity.ts, anime-mapping.ts).
 */
class AnimeSourceNames(
    private val http: HTTPClient,
    private val store: Store,
    /** Where the long list of shared shows is kept. */
    private val folder: File? = null,
    private val now: () -> Long = System::currentTimeMillis,
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
) {
    private val gate = Semaphore(4)
    private val asking = HashMap<String, Deferred<Found>>()
    private val names = HashMap<Int, List<String>>()
    private val sharedLock = Mutex()
    private var shared: SharedShows? = null
    private var retryAfter = 0L
    /** What was answered in the last hours: a show's episodes are all on one page. */
    private val pages = LinkedHashMap<String, Pair<Long, JsonElement?>>()

    /** Null entry: it is no anime, or not one that could be placed. `sure`: every place asked did answer. */
    private class Found(val entry: String? = null, val sure: Boolean = true)

    /** "kitsu:1:3" for the episode. `known`: the title is surely Japanese animation, which is worth asking further for. */
    suspend fun entry(id: String, imdb: String?, e: StreamEpisode, title: String, known: Boolean): String? {
        val pairs = AnimeCore.coordPairs(e.season.toDouble(), e.episode.toDouble(), e.imdbSeason?.toDouble(), e.imdbEpisode?.toDouble())
        // Any season below the first is a special, which has no sure number.
        if (pairs.isEmpty()) return null
        val key = "$id|${imdb ?: ""}|" + pairs.joinToString("|") { "${it.first.toInt()}:${it.second.toInt()}" } + (if (known) "|a" else "")
        kept(key)?.let { return it.entry }
        val work = synchronized(asking) {
            // One that has its answer may stand here a moment longer: whoever asks now is not given an old one.
            asking[key]?.takeIf { it.isActive } ?: scope.async {
                val found = if (eligible(id, e)) place(id, imdb, pairs, known) else newest(id, e.episode, title)
                if (found.sure) keep(key, found.entry)
                found
            }.also { one ->
                asking[key] = one
                one.invokeOnCompletion { synchronized(asking) { if (asking[key] === one) asking.remove(key) } }
            }
        }
        return work.await().entry
    }

    /** The names of an anime on Kitsu, for telling its sources from another show's. */
    suspend fun names(kitsu: Int): List<String> {
        synchronized(names) { names[kitsu] }?.let { return it }
        val a = orNull { get("https://kitsu.io/api/edge/anime/$kitsu") }.at("data").at("attributes").obj ?: return emptyList()
        val t = a["titles"]
        val all = (listOf("en", "en_us", "en_jp", "ja_jp").map { t.at(it).content } + a["canonicalTitle"].content + a["abbreviatedTitles"].array.orEmpty().map { it.string })
            .mapNotNull { it?.trim()?.ifEmpty { null } }.distinctBy { it.lowercase(Locale.ROOT) }
        synchronized(names) { names[kitsu] = all }
        return all
    }

    /** The Kitsu entry of a title from any of the anime listings. */
    suspend fun kitsu(id: String): Int? {
        val parts = id.split(":")
        val n = parts.getOrNull(1)?.toIntOrNull() ?: return null
        return if (parts[0] == "kitsu") n else orNull { relation(listing(parts[0]), n) }
    }

    /** Where the show's IMDb page has an entry, and its episode; no numbers for a film. */
    data class ImdbPlace(val id: String, val at: SeasonEpisode?)

    suspend fun imdb(kitsu: Int, episode: Int?): ImdbPlace? {
        val map = orNull { mapping("kitsu_id=$kitsu") }
        val id = map.at("mappings").at("imdb_id").text?.takeIf { it.startsWith("tt") } ?: return null
        // A film of a show has the show's page there, whose times aren't the film's.
        if (episode == null) return ImdbPlace(id, null).takeIf { map.at("mappings").at("type").string.let { it == null || it.equals("MOVIE", ignoreCase = true) } }
        val e = map.at("episodes").at("$episode")
        val s = e.at("seasonNumber").looseInt ?: return null
        val own = e.at("episodeNumber").looseInt ?: return null
        return if (s >= 0 && own >= 1) ImdbPlace(id, SeasonEpisode(s, own)) else null
    }

    // Kept

    private fun kept(key: String): Found? {
        val o = store.objectAt(KEPT)[key]
        val at = o.at("t").looseDouble ?: return null
        val entry = o.at("e").string
        // A show just announced is entered days later: a miss isn't believed for long.
        return Found(entry).takeIf { now() - at < (if (entry == null) 6 else 30 * 24) * HOUR }
    }

    private fun keep(key: String, entry: String?): Unit = synchronized(store) {
        val o = JsonObject(listOfNotNull("t" to JsonPrimitive(now()), entry?.let { "e" to JsonPrimitive(it) }).toMap())
        val all = store.objectAt(KEPT) + (key to o)
        val newest = if (all.size <= 400) all else all.entries.sortedByDescending { it.value.at("t").looseDouble ?: 0.0 }.take(400).associate { it.toPair() }
        store.set(KEPT, JsonObject(newest).toString())
    }

    // Asking

    /** Null: there is no such thing there. */
    private suspend fun get(url: String, within: Long = 8): JsonElement? {
        val r = send(HTTPRequest(url), within)
        if (r.status == 404) return null
        if (!r.ok) throw HTTPStatus(r.status)
        return r.json
    }

    private suspend fun send(r: HTTPRequest, within: Long = 8): HTTPResponse =
        gate.withPermit { withTimeoutOrNull(within * 1000) { http.send(r) } } ?: throw Unreachable()

    private suspend fun remembered(key: String, ask: suspend () -> JsonElement?): JsonElement? {
        synchronized(pages) { pages[key] }?.takeIf { now() - it.first < 6 * HOUR }?.let { return it.second }
        val said = ask()
        synchronized(pages) {
            pages.remove(key)
            pages[key] = now() to said
            while (pages.size > 40) pages.remove(pages.keys.first())
        }
        return said
    }

    private suspend fun <T> orNull(work: suspend () -> T?): T? =
        try { work() } catch (e: CancellationException) { throw e } catch (_: IOException) { null }

    private fun listing(prefix: String): String = if (prefix == "mal") "myanimelist" else prefix
    private suspend fun mapping(query: String): JsonElement? = remembered(query) { get("https://api.ani.zip/mappings?$query", within = 4) }
    private suspend fun relation(source: String, n: Int, to: String = "kitsu"): Int? = remembered("$source:$n") {
        Anime.arm(source, n.toLong()) { url, body ->
            val r = send(HTTPRequest(url, post = body))
            if (!r.ok) throw HTTPStatus(r.status)
            r.text
        }
    }.at(to).looseInt

    private suspend fun place(id: String, imdb: String?, pairs: List<Pair<Double, Double>>, known: Boolean): Found = try {
        var map: JsonElement? = null
        var kitsu: Int? = null
        if (SourceHistory.isAnimeListing(id)) {
            val parts = id.split(":")
            val n = parts[1].toIntOrNull()
            kitsu = if (parts[0] == "kitsu") n else relation(listing(parts[0]), n ?: 0)
        } else {
            val tt = id.startsWith("tt")
            map = mapping(if (tt) "imdb_id=${id.substringBefore(':')}" else "themoviedb_id=${id.substringAfterLast(':')}")
            if (map == null && !tt && imdb != null && imdb.startsWith("tt")) map = mapping("imdb_id=$imdb")
            val m = map.at("mappings")
            kitsu = m.at("kitsu_id").looseInt
            for ((field, source) in listOf("anidb_id" to "anidb", "anilist_id" to "anilist", "mal_id" to "myanimelist")) {
                if (kitsu == null) kitsu = m.at(field).looseInt?.let { relation(source, it) }
            }
            val show = if (tt) id else imdb
            if (kitsu == null && known && show != null) kitsu = sharedShows()?.anidb(show.substringBefore(':'))?.let { relation("anidb", it) }
        }
        if (kitsu == null) {
            Found()
        } else {
            if (map.at("mappings").at("kitsu_id").looseInt != kitsu) map = mapping("kitsu_id=$kitsu")
            Found(number(map, pairs)?.let { "kitsu:$kitsu:$it" } ?: sibling(kitsu, map, pairs))
        }
    } catch (_: IOException) {
        Found(sure = false)
    }

    /** Seasons of one show are entries of their own: the one that has this season. */
    private suspend fun sibling(kitsu: Int, map: JsonElement?, pairs: List<Pair<Double, Double>>): String? {
        val ids = map.at("mappings")
        val places = listOfNotNull(ids.at("thetvdb_id").text, ids.at("imdb_id").text).filter { it.isNotEmpty() }
        if (places.isEmpty()) return null
        val shows = sharedShows() ?: return null
        val mine = ids.at("anidb_id").looseInt ?: relation("kitsu", kitsu, to = "anidb")
        for (place in places) {
            for (anidb in shows.entries(place, season = pairs[0].first.toInt(), but = mine).take(4)) {
                val other = relation("anidb", anidb)?.takeIf { it != kitsu } ?: continue
                number(mapping("kitsu_id=$other"), pairs)?.let { return "kitsu:$other:$it" }
            }
        }
        return null
    }

    /** A season so new that nobody maps its episodes yet: the entry of the listing, or the one of just that name. */
    private suspend fun newest(id: String, episode: Int, title: String): Found {
        if (!SourceHistory.isAnimeListing(id)) return Found()
        kitsu(id)?.let { return Found("kitsu:$it:$episode") }
        val want = plain(title)
        val query = "filter%5Btext%5D=${title.trim().queryEncoded}&page%5Blimit%5D=8&sort=-userCount"
        val hits = (if (want.isEmpty()) null else orNull { get("https://kitsu.io/api/edge/anime?$query") }) ?: return Found(sure = false)
        val same = hits.at("data").array.orEmpty().filter {
            val a = it.at("attributes")
            plain(a.at("titles").at("en").string?.trim()?.ifEmpty { null } ?: a.at("canonicalTitle").string ?: "") == want
        }
        val best = same.firstOrNull { it.at("attributes").at("subtype").string == "TV" } ?: same.firstOrNull()
        return Found(best.at("id").looseInt?.let { "kitsu:$it:$episode" })
    }

    // Shows that several entries share

    /** anime-lists' file, a week old at most. It is long, so only what is asked of it is kept. */
    private suspend fun sharedShows(): SharedShows? = sharedLock.withLock {
        val file = folder?.let { File(it, "shared-anime.json") }
        if (shared == null && file != null) shared = try { SharedShows.of(file.readText()) } catch (_: IOException) { null }
        shared?.takeIf { now() - it.at < 7 * 24 * HOUR }?.let { return it }
        if (now() < retryAfter) return shared
        retryAfter = now() + 60_000
        val url = "https://raw.githubusercontent.com/Anime-Lists/anime-lists/master/anime-list-master.xml"
        val r = orNull { http.send(HTTPRequest(url, patience = 15.0)) }?.takeIf { it.ok } ?: return shared
        val read = SharedShows.of(xml = r.text, at = now())
        if (read.isEmpty) return shared
        shared = read
        if (file != null) try {
            folder!!.mkdirs()
            val next = File(folder, "shared-anime.json.new")
            next.writeText(read.json.toString())
            next.renameTo(file)
        } catch (_: IOException) {
            // It is asked for again at the next start.
        }
        read
    }

    companion object {
        private const val KEPT = "anime.entries.v2"
        private const val HOUR = 60 * 60 * 1000L

        /** Whether the episode has to be looked for at all. */
        fun eligible(id: String, e: StreamEpisode?): Boolean {
            if (e == null || e.kitsuStreamId != null) return false
            if (SourceHistory.isAnimeListing(id)) return (e.imdbSeason ?: 0) >= 1
            return (id.startsWith("tt") || id.startsWith("tmdb:tv:")) && (e.imdbSeason ?: e.season) >= 1
        }

        private val marks = Regex("\\p{M}+")
        private val between = Regex("[^a-z0-9]+")
        private fun plain(s: String): String =
            marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase(Locale.ROOT).split(between).filter { it.isNotEmpty() }.joinToString(" ")

        /** The episode's number in the entry, whose keys are just that (`findAnimeEntryNumber`). */
        internal fun number(map: JsonElement?, pairs: List<Pair<Double, Double>>): Int? {
            val episodes = map.at("episodes").obj?.takeIf { it.isNotEmpty() } ?: return null
            fun own(key: String, e: JsonElement): Int? = key.toIntOrNull()?.takeIf { it > 0 } ?: e.at("absoluteEpisodeNumber").int?.takeIf { it > 0 }
            for ((season, n) in pairs) {
                val there = episodes.entries.filter { it.value.at("seasonNumber").double == season }
                there.firstOrNull { it.value.at("episodeNumber").double == n }?.let { return own(it.key, it.value) }
                // It has the season and not the episode: never a guess.
                if (there.isNotEmpty()) return null
            }
            if (episodes.values.any { it.at("seasonNumber").double != null || it.at("episodeNumber").double != null }) return null
            for ((season, n) in pairs) if (season == 1.0) {
                episodes.entries.firstOrNull { it.key.toDoubleOrNull() == n || it.value.at("absoluteEpisodeNumber").double == n }?.let { return own(it.key, it.value) }
            }
            return null
        }
    }
}

/** Which entries of AniDB are a season of which show on TheTVDB and IMDb. */
internal class SharedShows(
    val at: Long,
    /** By the show's number at either: pairs of entry and season. */
    private val seasons: Map<String, List<Pair<Int, Int>>>,
    private val byImdb: Map<String, Int>,
) {
    val isEmpty: Boolean get() = seasons.isEmpty()
    fun anidb(imdb: String): Int? = byImdb[imdb]
    fun entries(show: String, season: Int, but: Int?): List<Int> = seasons[show].orEmpty().filter { it.second == season && it.first != but }.map { it.first }.distinct()

    val json: JsonObject
        get() = JsonObject(
            mapOf(
                "t" to JsonPrimitive(at),
                "s" to JsonObject(seasons.mapValues { (_, all) -> JsonArray(all.map { JsonArray(listOf(JsonPrimitive(it.first), JsonPrimitive(it.second))) }) }),
                "i" to JsonObject(byImdb.mapValues { JsonPrimitive(it.value) }),
            ),
        )

    companion object {
        private val tag = Regex("<anime\\b([^>]*)>")
        private val attribute = Regex("\\b(anidbid|tvdbid|imdbid|defaulttvdbseason|tmdbseason)=\"([^\"]*)\"")
        private val imdb = Regex("tt[0-9]+")

        fun of(xml: String, at: Long): SharedShows {
            val seasons = HashMap<String, MutableList<Pair<Int, Int>>>()
            val byImdb = HashMap<String, Int>()
            for (m in tag.findAll(xml)) {
                val a = attribute.findAll(m.groupValues[1]).associate { it.groupValues[1] to it.groupValues[2] }
                val anidb = a["anidbid"]?.toIntOrNull() ?: continue
                val film = a["imdbid"]?.takeIf(imdb::matches)
                if (film != null && (byImdb[film] ?: Int.MAX_VALUE) > anidb) byImdb[film] = anidb
                val season = a["defaulttvdbseason"]?.toIntOrNull() ?: a["tmdbseason"]?.toIntOrNull() ?: continue
                for (show in listOfNotNull(a["tvdbid"]?.takeIf { it.toIntOrNull() != null }, film)) seasons.getOrPut(show) { mutableListOf() } += anidb to season
            }
            return SharedShows(at, seasons, byImdb)
        }

        /** Null when it isn't what was written here. */
        fun of(text: String): SharedShows? {
            val o = parsed(text).obj ?: return null
            return SharedShows(
                at = o["t"].double?.toLong() ?: return null,
                seasons = o["s"].obj.orEmpty().mapValues { (_, v) -> v.array.orEmpty().mapNotNull { p -> (p.array?.getOrNull(0).int ?: return@mapNotNull null) to (p.array?.getOrNull(1).int ?: return@mapNotNull null) } },
                byImdb = o["i"].obj.orEmpty().entries.mapNotNull { (k, v) -> v.int?.let { k to it } }.toMap(),
            )
        }
    }
}
