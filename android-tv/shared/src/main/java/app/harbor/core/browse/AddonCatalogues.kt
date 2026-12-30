package app.harbor.core.browse

import app.harbor.tv.metaOf
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.addonBase
import app.harbor.tv.addonUrl
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

/* The installed addons' catalogues: which can be browsed, their pages, and the ones the profile pinned to a page. */

/** One of an installed addon's catalogues that opens as a page or a row. */
data class AddonCatalogue(
    /** The addon's id, the type and the catalogue's own id: the Mac's name for it. */
    val key: String,
    val addonId: String,
    val addon: String,
    val logo: String?,
    val base: String,
    val type: String,
    val catalogId: String,
    val name: String,
    /** The genres it can be narrowed to. */
    val genres: List<String> = emptyList(),
    /** What its genre filter is called: "genre" or "Genre". */
    val genreExtra: String = "genre",
    /** The extras it insists on, each with its first option. */
    val required: List<Extra> = emptyList(),
) {
    data class Extra(val name: String, val value: String)

    val id: String get() = key

    /** Its cards stand for several titles each. */
    val isCollections: Boolean get() = AddonCollections.isOne(type, catalogId, name)

    /** The path a page is asked on, `skip` titles in. */
    fun path(genre: String?, skip: Int): String {
        var extras = required.filter { genre == null || it.name.lowercase() != "genre" }
        if (genre != null) extras = extras + Extra(genreExtra, genre)
        val parts = extras.map { "${queryPart(it.name)}=${queryPart(it.value)}" } + listOfNotNull(if (skip > 0) "skip=$skip" else null)
        return "catalog/$type/$catalogId" + (if (parts.isEmpty()) "" else "/" + parts.joinToString("&")) + ".json"
    }

    /** By its type, its name, or what is in it. */
    fun isAnime(titles: List<Meta>): Boolean {
        if (type == "anime") return true
        val words = name.lowercase().split(Regex("[^\\p{L}\\p{N}_]+"))
        if (words.any { it in listOf("anime", "mal", "anilist", "kitsu", "aniworld", "crunchyroll", "funimation") }) return true
        val sample = titles.take(6)
        return sample.isNotEmpty() && sample.count { m -> listOf("kitsu:", "mal:", "anilist:").any { m.id.startsWith(it) } } * 2 >= sample.size
    }

    companion object {
        /** Every catalogue of these addons (their descriptors) that opens without being searched, in their order; of an addon installed twice, the first's. */
        fun of(addons: List<JsonObject>): List<AddonCatalogue> = addons.flatMap { a ->
            val url = a.content("transportUrl")
            val m = a.obj("manifest")
            val addonId = m?.content("id")
            if (url == null || m == null || addonId == null) return@flatMap emptyList()
            m.arr("catalogs").orEmpty().mapNotNull { el ->
                val c = el.obj() ?: return@mapNotNull null
                val type = c.content("type") ?: return@mapNotNull null
                val id = c.content("id") ?: return@mapNotNull null
                val name = c.content("name") ?: return@mapNotNull null
                if (type.lowercase() == "addon_catalog") return@mapNotNull null
                val extras = c.arr("extra").orEmpty().mapNotNull { it.obj() }
                val genre = extras.firstOrNull { it.content("name")?.lowercase() == "genre" }
                val required = mutableListOf<Extra>()
                for (e in extras) {
                    if (e.bool("isRequired") != true) continue
                    val n = e.content("name")
                    val first = e.strings("options")?.firstOrNull()
                    if (n == null || n == "search" || first == null) return@mapNotNull null
                    required.add(Extra(n, first))
                }
                AddonCatalogue(
                    "$addonId-$type-$id", addonId, m.content("name") ?: addonId, m.content("logo"), addonBase(url), type, id, name,
                    genre?.strings("options").orEmpty().filter { it.isNotEmpty() }, genre?.content("name") ?: "genre", required,
                )
            }
        }.distinctBy { it.key }

        /** "Popular Movies" and "popular" are one row. */
        fun plainName(name: String): String = name.lowercase().replace(Regex("[^a-z0-9]+"), " ").split(' ')
            .filter { it.isNotEmpty() && it !in listOf("movies", "movie", "series", "shows", "show", "tv") }.joinToString(" ")
    }
}

private fun queryPart(s: String) = formEncoded(s).replace("+", "%20")

/** A catalogue that can be searched, whichever way its manifest says so. */
data class SearchableCatalogue(
    val addonId: String,
    val addon: String,
    val logo: String?,
    val base: String,
    val type: String,
    val catalogId: String,
    val isCollections: Boolean,
) {
    fun url(query: String): String = addonUrl(base, "catalog/$type/$catalogId/search=${queryPart(query)}.json")

    /** AIOMetadata's own search is long; the others' answers are cut shorter. */
    val isLong: Boolean get() = addonId.lowercase() in listOf("com.aio.metadata", "aio-metadata")

    companion object {
        fun of(addons: List<JsonObject>): List<SearchableCatalogue> = addons.flatMap { a ->
            val url = a.content("transportUrl")
            val m = a.obj("manifest")
            val addonId = m?.content("id")
            if (url == null || m == null || addonId == null) return@flatMap emptyList()
            m.arr("catalogs").orEmpty().mapNotNull { el ->
                val c = el.obj() ?: return@mapNotNull null
                val type = c.content("type") ?: return@mapNotNull null
                val id = c.content("id") ?: return@mapNotNull null
                val searches = c.arr("extra").orEmpty().any { it.obj()?.get("name").text() == "search" } || c.strings("extraSupported")?.contains("search") == true
                if (type.lowercase() == "addon_catalog" || !searches) return@mapNotNull null
                SearchableCatalogue(addonId, m.content("name") ?: addonId, m.content("logo"), addonBase(url), type, id, AddonCollections.isOne(type, id, c.content("name")))
            }
        }
    }
}

/** Reads addon catalogues. */
class CatalogueClient(private val fetch: Fetch = NetFetch) {
    /** The titles; throws when the addon doesn't answer or says no. */
    suspend fun titles(url: String): List<Meta> {
        val answer = try {
            fetch.get(url, mapOf("Accept" to "application/json"))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw BrowseFailure.Unreachable
        }
        val o = answer.json.obj()
        if (!answer.ok || o == null) throw BrowseFailure.Refused(answer.status)
        return o.arr("metas").orEmpty().mapNotNull(::metaOf).filter { it.id.isNotEmpty() }
    }
}

/** A row's pages: the first says how long this addon's pages are. */
class CataloguePages(private val client: CatalogueClient, private val catalogue: AddonCatalogue, private val genre: String? = null) {
    @Volatile private var size = 20

    suspend fun page(n: Int): List<Meta> {
        val got = client.titles(addonUrl(catalogue.base, catalogue.path(genre, (n - 1) * size)))
        if (n == 1 && got.isNotEmpty()) size = got.size
        return got
    }
}

/** An addon's catalogue as a row. */
fun AddonCatalogue.row(client: CatalogueClient, gate: suspend (List<Meta>) -> List<Meta>): RowSpec {
    val pages = CataloguePages(client, this)
    return RowSpec("addon:$key", name, addon = addon) { gate(pages.page(it)) }
}

/** An addon's catalogue as a page of its own. */
fun AddonCatalogue.grid(client: CatalogueClient, genre: String? = null, gate: suspend (List<Meta>) -> List<Meta>): TitleGrid =
    TitleGrid { _, before -> gate(client.titles(addonUrl(base, path(genre, before)))) }

/**
 * The catalogues pinned to Home, Movies, Shows and Anime, on this device (`harbor.pinnedcatalogs.v1`,
 * in the Mac app's own shape). Twelve at most.
 */
class PinnedCatalogues(store: KeyStore) {
    enum class Section { HOME, MOVIES, SHOWS, ANIME;
        val raw: String get() = name.lowercase()
        companion object { fun of(s: String?): Section? = entries.firstOrNull { it.raw == s } }
    }

    /** As stored: what this version doesn't know is written back as it was. */
    private val items: MutableList<JsonObject> =
        store.string(STORE_KEY)?.let { Answer(200, it).json.arr() }.orEmpty().mapNotNull { it.obj() }.toMutableList()

    fun save(store: KeyStore) = store.set(STORE_KEY, JsonArray(items).toString())

    val isFull: Boolean get() = items.size >= MOST

    /** Where a catalogue is pinned; empty when it isn't. */
    fun sections(id: String): Set<Section> = items.firstOrNull { it.content("id") == id }?.let(::sectionsOf).orEmpty()

    private fun sectionsOf(o: JsonObject): Set<Section> =
        o.strings("sections")?.mapNotNull(Section::of)?.toSet() ?: setOf(Section.of(o.content("section")) ?: Section.HOME)

    /** Pins it to these pages, or takes it off with none. False when twelve are pinned already. */
    fun pin(c: AddonCatalogue, to: Set<Section>): Boolean {
        val at = items.indexOfFirst { it.content("id") == c.key }
        if (to.isEmpty()) {
            if (at >= 0) items.removeAt(at)
            return true
        }
        val list = JsonArray(Section.entries.filter { it in to }.map { JsonPrimitive(it.raw) })
        if (at >= 0) {
            items[at] = JsonObject(items[at] + ("sections" to list))
            return true
        }
        if (isFull) return false
        items.add(buildJsonObject {
            put("id", JsonPrimitive(c.key))
            put("source", JsonPrimitive("catalog"))
            put("name", JsonPrimitive(c.name))
            put("sections", list)
            put("params", JsonObject(mapOf("base" to JsonPrimitive(c.base), "type" to JsonPrimitive(c.type), "id" to JsonPrimitive(c.catalogId))))
        })
        return true
    }

    /** The pinned catalogues of a page as its rows. */
    fun rows(section: Section, client: CatalogueClient): List<RowSpec> = items.mapNotNull { o ->
        if (o.content("source") != "catalog" || section !in sectionsOf(o)) return@mapNotNull null
        val id = o.content("id") ?: return@mapNotNull null
        val name = o.content("name") ?: return@mapNotNull null
        val p = o.obj("params") ?: return@mapNotNull null
        val base = p.content("base") ?: return@mapNotNull null
        val type = p.content("type") ?: return@mapNotNull null
        val cat = p.content("id") ?: return@mapNotNull null
        val pages = CataloguePages(client, AddonCatalogue(id, "", "", null, base, type, cat, name))
        RowSpec("pinned:$id", name, own = true) { pages.page(it) }
    }

    companion object {
        const val MOST = 12
        const val STORE_KEY = "harbor.pinnedcatalogs.v1"
    }
}
