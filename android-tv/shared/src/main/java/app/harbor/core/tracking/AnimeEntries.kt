package app.harbor.core.tracking

import app.harbor.core.home.quietly
import app.harbor.core.streams.array
import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.titles.SeasonEpisode
import app.harbor.core.titles.aired
import app.harbor.core.titles.releasedEpisodes
import app.harbor.core.titles.tmdbId
import app.harbor.tv.Anime
import app.harbor.tv.AnimeEntry
import app.harbor.tv.AnimeTarget
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.Video
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

// Which entry of the anime lists holds an episode, and which episode of it that is (AnimeEntries.swift):
// a show's seasons are entries of their own there.

/** An entry's numbers on the sites that list anime. */
data class AnimeEntryIds(val kitsu: Int? = null, val aniList: Int? = null, val mal: Int? = null)

/** An episode where the lists count it. */
data class AnimeAt(val ids: AnimeEntryIds, val episode: Int) {
    val target: AnimeTarget get() = AnimeTarget((ids.kitsu ?: 0).toLong(), episode, ids.mal?.toLong(), ids.aniList?.toLong())
}

/** What ani.zip knows of an entry: its numbers, and where each of its episodes aired. */
data class AniZip(val ids: AnimeEntryIds, private val episodes: List<Episode> = emptyList(), val type: String? = null, val imdb: String? = null) {
    data class Episode(val key: Int?, val season: Int?, val episode: Int?, val absolute: Int?) {
        val number: Int? get() = (key ?: absolute)?.takeIf { it > 0 }
    }

    /** The entry's own number for an episode listed at `at`; null where another entry has it. */
    fun number(at: SeasonEpisode): Int? {
        if (episodes.isEmpty()) return null
        val there = episodes.filter { it.season == at.season }
        there.firstOrNull { it.episode == at.episode }?.let { return it.number }
        // A season it knows without that episode: never guessed.
        if (there.isNotEmpty()) return null
        // A new entry may say only its own numbers, which are the first season's.
        if (at.season != 1 || placed) return null
        return episodes.firstOrNull { it.key == at.episode || it.absolute == at.episode }?.number
    }

    /** It says of its episodes where they aired. */
    private val placed: Boolean get() = episodes.any { it.season != null || it.episode != null }

    /** False for a page without its episodes yet: which season it is, only its place among the others tells. */
    val seasoned: Boolean get() = episodes.any { it.season != null }

    fun lists(season: Int): Boolean = episodes.any { it.season == season }

    /** The last episode it lists of a season. */
    fun end(season: Int): Int = episodes.filter { it.season == season }.mapNotNull { it.episode }.maxOrNull() ?: 0

    /** A film is an entry of one episode, and no show's. */
    fun fits(film: Boolean): Boolean = if (film) type == FILM || episodes.count { it.key != null } <= 1 else type != FILM

    /** Found by a TMDB number, which a show and a film may share: IMDb's must not say otherwise, and has to agree where a film is likely. */
    fun isShow(imdb: String?): Boolean = if (imdb != null && this.imdb != null) imdb == this.imdb else type == null || type == "TV" || type == "ONA"

    /** The last season it covers; one without seasons covers the first. */
    val lastSeason: Int get() = maxOf(1, episodes.mapNotNull { it.season }.maxOrNull() ?: 1)

    companion object {
        private const val FILM = "MOVIE"

        fun of(o: JsonObject): AniZip {
            val m = o["mappings"].obj
            val all = o["episodes"].obj.orEmpty().mapNotNull { (k, v) ->
                v.obj?.let { Episode(k.toIntOrNull()?.takeIf { n -> n > 0 }, it["seasonNumber"].looseInt, it["episodeNumber"].looseInt, it["absoluteEpisodeNumber"].looseInt) }
            }
            return AniZip(AnimeEntryIds(m?.get("kitsu_id").looseInt, m?.get("anilist_id").looseInt, m?.get("mal_id").looseInt), all.sortedBy { it.key ?: Int.MAX_VALUE }, m?.get("type").content, m?.get("imdb_id").content)
        }
    }
}

/** The entries after one, in the order they came out. `whole`: nothing on the way was out of reach. */
data class AnimeChain(val ids: List<Int>, val whole: Boolean = true)

/** Asked by one caller at a time. */
class AnimeEntries(private val send: Send) {
    private class Page(val zip: AniZip?)
    /** `sure`: the entry says that it has the episode. */
    private class Found(val at: AnimeAt, val sure: Boolean)
    private val pages = HashMap<String, Page>()
    private val chains = HashMap<Int, AnimeChain>()

    /** Null where there is none; throws where it is out of reach. */
    private suspend fun page(key: String): AniZip? {
        pages[key]?.let { return it.zip }
        val r = send.call("GET", "https://api.ani.zip/mappings?$key", headers = mapOf("Accept" to "application/json"))
        if (!r.ok && r.status != 404 && r.status != 400) throw Refused(r.status)
        val p = r.takeIf { it.ok }?.json.obj?.let(AniZip::of)?.takeIf { it.ids != AnimeEntryIds() }
        if (pages.size > 200) pages.clear()
        pages[key] = Page(p)
        return p
    }

    /** An entry's page by its number on one of the sites, with the numbers the page lacks from elsewhere. */
    private suspend fun entry(scheme: String, id: Int): AniZip? {
        val p = quietly { page("${scheme}_id=$id") } ?: AniZip(AnimeEntryIds())
        var ids = when (scheme) {
            "kitsu" -> p.ids.copy(kitsu = p.ids.kitsu ?: id)
            "mal" -> p.ids.copy(mal = p.ids.mal ?: id)
            "anilist" -> p.ids.copy(aniList = p.ids.aniList ?: id)
            else -> p.ids
        }
        if (ids.mal == null || ids.aniList == null) {
            val o = quietly { Anime.arm(if (scheme == "mal") "myanimelist" else scheme, id.toLong(), ::post) }
            if (o != null) ids = AnimeEntryIds(ids.kitsu ?: o["kitsu"].looseInt, ids.aniList ?: o["anilist"].looseInt, ids.mal ?: (o["myanimelist"].looseInt ?: o["mal"].looseInt))
            // A whole season is looked up episode by episode.
            if (o != null) pages.computeIfPresent("${scheme}_id=$id") { _, _ -> Page(p.copy(ids = ids)) }
        }
        return p.copy(ids = ids).takeIf { ids != AnimeEntryIds() }
    }

    private suspend fun post(url: String, json: String): String =
        send.call("POST", url, Parser.parseToJsonElement(json), headers = mapOf("Accept" to "application/json")).let { if (it.ok) it.body else throw Refused(it.status) }

    /** The show's first entry, or the film's, by how IMDb or TMDB knows it. */
    private suspend fun base(ids: List<String>, film: Boolean): AniZip? {
        val imdb = ids.firstOrNull { it.startsWith("tt") }?.substringBefore(':')
        for (id in ids) {
            val found = if (id.startsWith("tt")) quietly { page("imdb_id=${id.substringBefore(':')}") }
            else tmdbId(id)?.takeIf { it.first == "tv" }?.let { quietly { page("themoviedb_id=${it.second}") } }?.takeIf { it.isShow(imdb) }
            if (found?.fits(film) == true) return found
        }
        return null
    }

    /**
     * The entry that holds an episode, or the film's; null for what no list has, and where it isn't certain.
     * `ids`: the title's own id, then its others. `listed`: null for a film. `aired`: where IMDb has the episode, if
     * the addon says; it decides, unless the list's own number is surely another episode.
     */
    suspend fun at(ids: List<String>, videoId: String, listed: SeasonEpisode?, film: Boolean, aired: SeasonEpisode? = null): AnimeAt? {
        (AnimeEntry.of(videoId) ?: ids.firstNotNullOfOrNull(AnimeEntry::of))?.let { own ->
            val n = (own.episode ?: if (film) 1 else listed?.episode)?.takeIf { it >= 1 } ?: return null
            return entry(own.scheme, own.id.toInt())?.let { AnimeAt(it.ids, n) }
        }
        if (film) return base(ids, film = true)?.let { AnimeAt(it.ids, 1) }
        val places = listOfNotNull(aired, listed).distinct()
        if (places.isEmpty() || places.any { it.season < 1 || it.episode < 1 }) return null
        val first = base(ids, film = false) ?: return null
        val found = places.map { p -> first.number(p)?.let { Found(AnimeAt(first.ids, it), true) } ?: later(first, p) }
        return found.first()?.at?.takeIf { at -> found.all { it == null || !it.sure || it.at == at } }
    }

    /** The furthest of `videos` in each entry they belong to, in the order they stand on the page. */
    suspend fun furthest(ids: List<String>, videos: List<Video>): List<AnimeAt> {
        val out = ArrayList<AnimeAt>()
        for (v in videos) {
            if (v.season < 1 && AnimeEntry.of(v.id) == null) continue
            val at = at(ids, v.id, SeasonEpisode(v.season, v.episode), film = false, v.aired) ?: return out
            val i = out.indexOfFirst { it.ids == at.ids }
            if (i < 0) out += at else if (at.episode > out[i].episode) out[i] = at
        }
        return out
    }

    /** Where the lists stand once these episodes of a show are ticked by hand; only what is out counts. */
    suspend fun ticked(m: Meta, episodes: List<Pair<Int, Int>>, now: Long = System.currentTimeMillis()): List<AnimeAt> {
        val out = releasedEpisodes(m.videos, now).map { it.season to it.episode }.toSet()
        val wanted = episodes.toSet()
        return furthest(listOfNotNull(m.id, m.imdb_id).distinct(), m.videos.filter { (it.season to it.episode).let { at -> at in out && at in wanted } })
    }

    private suspend fun chain(after: Int): AnimeChain =
        chains[after] ?: AnimeSequels.after(after, ::relations).also { if (it.whole && it.ids.isNotEmpty()) chains[after] = it }

    /**
     * The later entry that holds an episode, and its number there. A season can be two entries, so counting seasons
     * names the wrong one: the entries' own lists of episodes decide. Only a season that none of them lists is
     * counted, over the entries whose episodes aren't listed yet, and only if all could be read.
     */
    private suspend fun later(first: AniZip, at: SeasonEpisode): Found? {
        suspend fun named(id: Int, number: Int, sure: Boolean = false) = entry("anilist", id)?.let { Found(AnimeAt(it.ids, number), sure) }
        val chain = chain(first.ids.aniList ?: return null)
        var whole = chain.whole
        val all = ArrayList<Pair<Int, AniZip?>>()
        for (id in chain.ids) {
            val p = try {
                page("anilist_id=$id")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                whole = false
                continue
            }
            if (p?.seasoned == true) p.number(at)?.let { return named(id, it, sure = true) }
            all += id to p
        }
        if (!whole) return null

        // Just out: its season's last entry doesn't list it yet.
        all.filter { (_, p) -> p?.lists(at.season) == true }.maxByOrNull { (_, p) -> p!!.end(at.season) }?.let { (id, p) ->
            val end = p!!.end(at.season)
            if (at.episode <= end) return null
            return p.number(SeasonEpisode(at.season, end))?.let { named(id, it + at.episode - end) }
        }
        if (first.lists(at.season)) return null
        var count = first.lastSeason
        for ((id, p) in all) {
            if (p?.seasoned == true) { count = maxOf(count, p.lastSeason); continue }
            count++
            if (count == at.season) return named(id, at.episode)
        }
        return null
    }

    private suspend fun relations(id: Int): JsonObject? = quietly {
        val body = buildJsonObject { put("query", AnimeSequels.QUERY); putJsonObject("variables") { put("id", id) } }
        send.call("POST", TrackerCalls.ANILIST, body, headers = mapOf("Accept" to "application/json")).json.path("data", "Media").obj
    }
}

/** The seasons after an entry, in the order they came out, without films and extras (anilist/relations.ts). */
internal object AnimeSequels {
    const val QUERY = "query (\$id: Int) { Media(id: \$id, type: ANIME) { relations { edges { relationType(version: 2) " +
        "node { id format seasonYear startDate { year } } } } } }"

    private class Found(val id: Int, val year: Int, val format: String?)

    suspend fun after(id: Int, ask: suspend (Int) -> JsonObject?): AnimeChain {
        val seen = hashSetOf(id)
        val found = ArrayList<Found>()
        var all = 0
        var whole = true
        var line = listOf(id to 0)
        while (line.isNotEmpty() && all < 20) {
            val next = ArrayList<Pair<Int, Int>>()
            for ((at, way) in line) for (e: JsonElement in ask(at).also { if (it == null) whole = false }.path("relations", "edges").array.orEmpty()) {
                val kind = e.path("relationType").content
                val n = e.path("node").obj ?: continue
                val to = n["id"].looseInt ?: continue
                if (kind != "SEQUEL" && kind != "PREQUEL" || n["format"].content == "MOVIE" || !seen.add(to)) continue
                val there = way + if (kind == "SEQUEL") 1 else -1
                all++
                next += to to there
                if (there >= 0) found += Found(to, n["seasonYear"].looseInt ?: n["startDate"].path("year").looseInt ?: Int.MAX_VALUE, n["format"].content)
            }
            line = next
        }
        // One without a year isn't out yet: it comes last.
        return AnimeChain(found.filter { it.format != "OVA" && it.format != "SPECIAL" }.sortedBy { it.year }.map { it.id }, whole && all < 20)
    }
}
