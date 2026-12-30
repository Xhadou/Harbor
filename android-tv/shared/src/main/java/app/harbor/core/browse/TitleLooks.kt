package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.security.MessageDigest

/* How titles are shown, by the profile's settings. */

/** `animeTitleLanguage`: the one of an anime's names its card carries. */
enum class AnimeNaming {
    ENGLISH, ROMAJI, NATIVE;

    fun pick(english: String?, romaji: String?, native: String?): String? = when (this) {
        ENGLISH -> english ?: romaji ?: native
        ROMAJI -> romaji ?: english ?: native
        NATIVE -> native ?: romaji ?: english
    }

    /** Of an anime as MyAnimeList lists it: the name there is the romaji one. */
    fun ofMal(n: JsonObject): String? {
        val other = n.obj("alternative_titles")
        return pick(other?.content("en"), n.content("title"), other?.content("ja"))
    }

    companion object {
        fun named(s: String?): AnimeNaming? = entries.firstOrNull { it.name.lowercase() == s }
    }
}

/** `tmdbImageLangs`: the languages artwork is wanted in, best first; null stands for the title's own. */
data class ArtLanguages(
    val wanted: List<String?> = listOf("en", null),
    /** The language of the titles, the next choice after those. */
    val titles: String = "",
) {
    /** Whether the usual English artwork isn't what is wanted, so that a title's own list of it is asked for. */
    val differs: Boolean get() = wanted.firstOrNull() != "en" || !(titles.isEmpty() || titles == "en")

    /** The path of the best of TMDB's posters or logos for this profile: by language, then as voted. */
    fun best(images: JsonArray?, original: String?): String? {
        val own = original?.lowercase()?.substringBefore("-")
        val order = mutableListOf<String?>()
        fun add(c: String?) {
            if (c !in order) order.add(c)
        }
        for (c in wanted) if (c != null) add(c) else {
            if (own != null) add(own)
            add(null)
        }
        if (titles.isNotEmpty()) add(titles)
        add("en")
        if (own != null) add(own)
        add(null)
        fun rank(o: JsonObject) = order.indexOf(o.content("iso_639_1")).let { if (it < 0) order.size else it }
        return images.orEmpty().mapNotNull { it.obj() }.filter { it.content("file_path") != null }
            .sortedWith(compareBy<JsonObject> { rank(it) }.thenByDescending { it.num("vote_average") ?: 0.0 })
            .firstOrNull()?.content("file_path")
    }

    companion object {
        fun of(names: List<String>, titles: String): ArtLanguages {
            val out = mutableListOf<String?>()
            for (n in names) {
                val original = n.trim().lowercase() == "original"
                val one = if (original) null else BrowseOptions.code(n)
                if (one == null && !original) continue
                if (one !in out) out.add(one)
            }
            return ArtLanguages(out.ifEmpty { listOf("en", null) }, titles.lowercase().substringBefore("-"))
        }
    }
}

/** A title by its IMDb id, as TMDB has it. */
private typealias ByImdb = suspend (imdb: String, type: String) -> BrowseTitle?

private fun tmdbId(id: String): Pair<String, String>? {
    val p = id.split(':')
    return if (p.size >= 3 && p[0] == "tmdb" && (p[1] == "movie" || p[1] == "tv") && p[2].toIntOrNull() != null) p[1] to p[2] else null
}

private suspend fun <T> orNull(block: suspend () -> T): T? = try {
    block()
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    null
}

/** TMDB wants the languages named; the title's own isn't known yet, so the common ones go along. */
fun everyLanguage(art: ArtLanguages): String =
    (art.wanted.filterNotNull() + listOf(art.titles, "en", "ja", "ko", "zh", "fr", "es", "de", "it", "hi", "pt", "ru", "tr", "sv", "da", "no", "ar", "pl", "nl"))
        .filter { it.isNotEmpty() }.distinct().joinToString(",") + ",null"

/** A title's poster in the artwork's language, as TMDB lists them; null where it has none. */
suspend fun TmdbBrowse.poster(of: String, type: String, title: ByImdb): String? {
    if (!hasKey) return null
    val (kind, number) = tmdbId(of) ?: of.takeIf { it.startsWith("tt") }?.let { id -> orNull { title(id, type) }?.let { it.kind to it.number.toString() } } ?: return null
    val o = orNull { get("$kind/$number", mapOf("append_to_response" to "images", "include_image_language" to everyLanguage(options.art))) } ?: return null
    return options.art.best(o.obj("images")?.arr("posters"), o.content("original_language"))?.let { tmdbImage(it, "w342") }
}

/**
 * The language each title was made in, by TMDB: for Home's languages. Empty where TMDB doesn't know
 * the title; one that couldn't be asked about is left out.
 */
suspend fun TmdbBrowse.languages(of: List<Pair<String, String>>, title: ByImdb): Map<String, String> = coroutineScope {
    // TMDB is asked six at a time as it is; a few more wait their turn.
    val gate = Semaphore(8)
    of.map { (id, type) ->
        async {
            gate.withPermit {
                orNull {
                    val t = tmdbId(id)
                    id to if (t != null) get("${t.first}/${t.second}").content("original_language").orEmpty()
                    else if (id.startsWith("tt")) title(id, type)?.language.orEmpty() else ""
                }
            }
        }
    }.awaitAll().filterNotNull().toMap()
}

/** An anime's name as the profile wants it, from Kitsu's own list of them. */
suspend fun animeName(kitsu: Int, naming: AnimeNaming, fetch: Fetch = NetFetch): String? {
    val r = orNull { fetch.get("https://kitsu.io/api/edge/anime/$kitsu", mapOf("Accept" to "application/vnd.api+json")) } ?: return null
    if (!r.ok) return null
    val a = r.json.obj()?.obj("data")?.obj("attributes") ?: return null
    val t = a.obj("titles")
    return naming.pick(t?.content("en"), t?.content("en_jp"), t?.content("ja_jp")) ?: a.content("canonicalTitle")
}

/** The names of these anime ("kitsu:…"), by id; one that couldn't be asked about is left out. */
suspend fun animeNames(ids: List<String>, naming: AnimeNaming, fetch: Fetch = NetFetch): Map<String, String> = coroutineScope {
    ids.filter { it.startsWith("kitsu:") }.map { id ->
        async {
            val n = id.drop(6).takeWhile { it != ':' }.toIntOrNull()
            n?.let { animeName(it, naming, fetch) }?.let { id to it }
        }
    }.awaitAll().filterNotNull().toMap()
}

/** `heroFeed`: what fills the big picture on Home. */
enum class HeroFeed {
    TRENDING, TRAKT, SIMKL, CLASSIC;

    companion object {
        fun byTurns(a: List<Meta>, b: List<Meta>): List<Meta> =
            (0 until maxOf(a.size, b.size)).flatMap { listOfNotNull(a.getOrNull(it), b.getOrNull(it)) }

        fun trakt(list: JsonElement?, kind: String): List<Meta> = list.arr().orEmpty().mapNotNull { e ->
            val o = e.obj()?.obj(kind) ?: return@mapNotNull null
            val imdb = o.obj("ids")?.content("imdb")?.takeIf { it.startsWith("tt") } ?: return@mapNotNull null
            val name = o.content("title") ?: return@mapNotNull null
            Meta(
                id = imdb, type = if (kind == "movie") "movie" else "series", name = name, description = o.content("overview"),
                releaseInfo = o.int("year")?.toString(), imdb_id = imdb,
            )
        }

        fun simkl(list: JsonArray?, type: String): List<Meta> = list.orEmpty().mapNotNull { e ->
            val o = e.obj() ?: return@mapNotNull null
            val imdb = o.obj("ids")?.content("imdb")?.takeIf { it.startsWith("tt") } ?: return@mapNotNull null
            val name = o.content("title") ?: return@mapNotNull null
            Meta(id = imdb, type = type, name = name, description = o.content("overview"), releaseInfo = o.content("release_date")?.takeLast(4), imdb_id = imdb)
        }
    }
}

/**
 * `addonOnlyMetadata` and `metadataSources`: with Harbor's built-in details switched off, which
 * installed addon, fanart.tv or TMDB says what on a title's page. The first with something to say wins.
 * `addons` are the installed ones that serve `meta`.
 */
class MetaSources(
    settings: JsonObject?,
    addons: List<Installed>,
    private val tmdb: Boolean,
    private val fanart: Boolean = false,
) {
    enum class Section { TITLE, DESCRIPTION, BACKDROP, LOGO, EPISODES, CAST, TRAILERS;
        val raw: String get() = name.lowercase()
    }

    data class Installed(val name: String, val base: String)

    /** `base` is the addon it is; null for TMDB and fanart.tv. */
    data class Source(val id: String, val name: String, val base: String?)

    /** Only the installed addons, and services the profile has a key for, are asked. */
    val strict: Boolean = settings?.bool("addonOnlyMetadata") ?: false
    private val saved: Map<String, List<String>> = settings?.obj("metadataSources")?.let { o -> o.keys.associateWith { o.strings(it).orEmpty() } }.orEmpty()
    private val addons = addons.map { Source("addon:" + key(it.base), it.name, it.base) }.distinctBy { it.id }

    /** The sources of a section in the profile's order, ones it never placed last. */
    fun chain(s: Section): List<Source> {
        val all = addons +
            listOfNotNull(Source("fanart", "Fanart.tv", null).takeIf { fanart && (s == Section.BACKDROP || s == Section.LOGO) }) +
            listOfNotNull(Source("tmdb", "TMDB", null).takeIf { tmdb && s != Section.EPISODES })
        val kept = saved[s.raw].orEmpty().mapNotNull { id -> all.firstOrNull { it.id == id } }
        return (kept + all).distinctBy { it.id }
    }

    /** Whether the profile put the section's sources in an order of its own. */
    fun isPlaced(s: Section): Boolean = !saved[s.raw].isNullOrEmpty()

    /** Whether TMDB's cast or trailers stand before the addons'. */
    fun tmdbLeads(s: Section): Boolean = chain(s).firstOrNull()?.id == "tmdb"

    /** What the sources say of a title, each section from the first that has it. `ask` reads the addon at `base`. */
    suspend fun resolve(m: Meta, tmdb: Meta?, fanart: Meta? = null, ask: suspend (base: String, type: String, id: String) -> Meta?): Meta {
        val theirs = coroutineScope {
            addons.map { a -> async { a.id to a.base?.let { base -> orNull { ask(base, m.type, m.id) } } } }.awaitAll().toMap()
        } + mapOf("tmdb" to tmdb, "fanart" to fanart)
        fun <T> first(s: Section, pick: (Meta) -> T?): T? = chain(s).firstNotNullOfOrNull { theirs[it.id]?.let(pick) }
        fun said(s: String?) = s?.takeIf { it.isNotBlank() }
        return m.copy(
            name = first(Section.TITLE) { said(it.name) } ?: m.name,
            description = first(Section.DESCRIPTION) { said(it.description) } ?: m.description,
            background = first(Section.BACKDROP) { said(it.background) } ?: m.background,
            logo = first(Section.LOGO) { said(it.logo) } ?: m.logo,
            videos = first(Section.EPISODES) { it.videos.ifEmpty { null } } ?: m.videos,
        )
    }

    companion object {
        /** `metadataAddonOrder`: the addons named there first and in that order, the rest as they were. */
        fun ordered(addons: List<Installed>, settings: JsonObject?): List<Installed> {
            val order = settings?.strings("metadataAddonOrder").orEmpty()
            if (order.isEmpty()) return addons
            return addons.sortedBy { order.indexOf(key(it.base)).let { i -> if (i < 0) Int.MAX_VALUE else i } }
        }

        /** The address told apart without being written down, since it may hold a key. */
        fun key(base: String): String = MessageDigest.getInstance("SHA-256").digest(base.removeSuffix("/manifest.json").toByteArray())
            .joinToString("") { "%02x".format(it) }

        /** `metadataSources` with the section in this order; null gives it back its usual one. */
        fun placing(settings: JsonObject?, s: Section, ids: List<String>?): JsonObject {
            val o = settings?.obj("metadataSources").orEmpty().toMutableMap()
            if (ids == null) o.remove(s.raw) else o[s.raw] = JsonArray(ids.map { JsonPrimitive(it) })
            return JsonObject(o)
        }
    }
}
