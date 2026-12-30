package app.harbor.core.tracking

import app.harbor.core.streams.array
import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.titles.SeasonEpisode
import app.harbor.core.titles.aired
import app.harbor.core.titles.releasedEpisodes
import app.harbor.core.titles.tmdbId
import app.harbor.tv.AnimeEntry
import app.harbor.tv.AnimeTarget
import app.harbor.tv.Meta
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
    val placed: Boolean get() = episodes.any { it.season != null || it.episode != null }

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

/** Asked by one caller at a time. */
class AnimeEntries(private val send: Send) {
    private class Page(val zip: AniZip?)
    private val pages = HashMap<String, Page>()
    private val chains = HashMap<Int, List<Int>>()

    private suspend fun json(url: String): Reply? = try {
        send.call("GET", url, headers = mapOf("Accept" to "application/json"))
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    private suspend fun page(key: String): AniZip? {
        pages[key]?.let { return it.zip }
        val r = json("https://api.ani.zip/mappings?$key") ?: return null
        if (!r.ok && r.status != 404 && r.status != 400) return null
        val p = r.takeIf { it.ok }?.json.obj?.let(AniZip::of)?.takeIf { it.ids != AnimeEntryIds() }
        if (pages.size > 200) pages.clear()
        pages[key] = Page(p)
        return p
    }

    /** An entry's page by its number on one of the sites, with the numbers the page lacks from elsewhere. */
    private suspend fun entry(scheme: String, id: Int): AniZip? {
        val p = page("${scheme}_id=$id") ?: AniZip(AnimeEntryIds())
        var ids = when (scheme) {
            "kitsu" -> p.ids.copy(kitsu = p.ids.kitsu ?: id)
            "mal" -> p.ids.copy(mal = p.ids.mal ?: id)
            "anilist" -> p.ids.copy(aniList = p.ids.aniList ?: id)
            else -> p.ids
        }
        if (ids.mal == null || ids.aniList == null) {
            val o = json("https://relations.yuna.moe/api/ids?source=${if (scheme == "mal") "myanimelist" else scheme}&id=$id")?.takeIf { it.ok }?.json.obj
            if (o != null) ids = AnimeEntryIds(ids.kitsu ?: o["kitsu"].looseInt, ids.aniList ?: o["anilist"].looseInt, ids.mal ?: (o["myanimelist"].looseInt ?: o["mal"].looseInt))
            // A whole season is looked up episode by episode.
            if (o != null) pages.computeIfPresent("${scheme}_id=$id") { _, _ -> Page(p.copy(ids = ids)) }
        }
        return p.copy(ids = ids).takeIf { ids != AnimeEntryIds() }
    }

    /** The show's first entry, or the film's, by how IMDb or TMDB knows it. */
    private suspend fun base(ids: List<String>, film: Boolean): AniZip? {
        val imdb = ids.firstOrNull { it.startsWith("tt") }?.substringBefore(':')
        for (id in ids) {
            val found = if (id.startsWith("tt")) page("imdb_id=${id.substringBefore(':')}")
            else tmdbId(id)?.takeIf { it.first == "tv" }?.let { page("themoviedb_id=${it.second}") }?.takeIf { it.isShow(imdb) }
            if (found?.fits(film) == true) return found
        }
        return null
    }

    /**
     * The entry that holds an episode, or the film's; null for what no list has, and where it isn't certain.
     * `ids`: the title's own id, then its others. `listed`: null for a film. `aired`: where IMDb has the episode, if
     * the addon says; it decides, unless the list's own number leads to another episode.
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
        val found = places.map { p -> first.number(p)?.let { AnimeAt(first.ids, it) } ?: later(first, p) }
        return found.first()?.takeIf { sure -> found.all { it == null || it == sure } }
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

    /**
     * The sequel that holds an episode. Only a season past what the first entry covers can be one's. A season in two
     * parts puts the later ones further along, so the entry has to say that it has the episode. One too new to say
     * so is taken at its place in the line.
     */
    private suspend fun later(first: AniZip, at: SeasonEpisode): AnimeAt? {
        val hop = at.season - first.lastSeason
        val n = first.ids.aniList ?: return null
        if (hop < 1) return null
        val chain = chains[n] ?: AnimeSequels.after(n, ::relations).also { if (it.isNotEmpty()) chains[n] = it }
        for (i in hop - 1 until chain.size) {
            val next = entry("anilist", chain[i]) ?: return null
            next.number(at)?.let { return AnimeAt(next.ids, it) }
            // A page that couldn't be had says nothing either way.
            if (!next.placed) return if (i == hop - 1 && "anilist_id=${chain[i]}" in pages) AnimeAt(next.ids, at.episode) else null
            if (next.lastSeason > at.season) return null
        }
        return null
    }

    private suspend fun relations(id: Int): JsonObject? = try {
        val body = buildJsonObject { put("query", AnimeSequels.QUERY); putJsonObject("variables") { put("id", id) } }
        send.call("POST", TrackerCalls.ANILIST, body, headers = mapOf("Accept" to "application/json")).json.path("data", "Media").obj
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}

/** The seasons after an entry, in the order they came out, without films and extras (anilist/relations.ts). */
internal object AnimeSequels {
    const val QUERY = "query (\$id: Int) { Media(id: \$id, type: ANIME) { relations { edges { relationType(version: 2) " +
        "node { id format seasonYear startDate { year } } } } } }"

    private class Found(val id: Int, val year: Int, val format: String?)

    suspend fun after(id: Int, ask: suspend (Int) -> JsonObject?): List<Int> {
        val seen = hashSetOf(id)
        val found = ArrayList<Found>()
        var all = 0
        var line = listOf(id to 0)
        while (line.isNotEmpty() && all < 20) {
            val next = ArrayList<Pair<Int, Int>>()
            for ((at, way) in line) for (e: JsonElement in ask(at).path("relations", "edges").array.orEmpty()) {
                val kind = e.path("relationType").content
                val n = e.path("node").obj ?: continue
                val to = n["id"].looseInt ?: continue
                if (kind != "SEQUEL" && kind != "PREQUEL" || n["format"].content == "MOVIE" || !seen.add(to)) continue
                val there = way + if (kind == "SEQUEL") 1 else -1
                all++
                next += to to there
                if (there >= 0) found += Found(to, n["seasonYear"].looseInt ?: n["startDate"].path("year").looseInt ?: 0, n["format"].content)
            }
            line = next
        }
        return found.filter { it.format != "OVA" && it.format != "SPECIAL" }.sortedBy { it.year }.map { it.id }
    }
}
