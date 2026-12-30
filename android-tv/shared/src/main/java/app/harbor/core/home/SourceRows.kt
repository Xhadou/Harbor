package app.harbor.core.home

import app.harbor.core.browse.AddonCatalogue
import app.harbor.core.browse.BrowseFailure
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.CatalogueClient
import app.harbor.core.browse.TitleGrid
import app.harbor.core.browse.cards
import app.harbor.core.browse.grid
import app.harbor.tv.Meta
import app.harbor.tv.addonBase
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.net.URLEncoder

/* Rows of folders on Home, brought as a file or from an address: each folder opens a list of TMDB or
 * Trakt, an addon's catalogue, or several. What this app doesn't know of them stays as it was. */

private fun JsonObject.value(k: String): String? = (this[k] as? JsonPrimitive)?.content?.takeIf { it.isNotBlank() && it != "null" }
private fun JsonObject.objects(k: String): List<JsonObject> = (this[k] as? JsonArray).orEmpty().map { it as? JsonObject ?: JsonObject(emptyMap()) }

data class SourceFolder(private val o: JsonObject, val id: String) {
    /** One of the lists a folder opens. */
    sealed class Kind {
        data class Catalogue(val addon: String, val type: String, val id: String) : Kind()
        data class Tmdb(val kind: String, val params: Map<String, String>) : Kind()
        data class Films(val series: Int) : Kind()
        data class Trakt(val list: String) : Kind()
        /** A list of a kind this app can't read. */
        data object Unknown : Kind()

        val needsKey: Boolean get() = this is Tmdb || this is Films
    }

    /** `title` is null for one without a name of its own. */
    data class Source(val id: String, val title: String?, val list: Kind)

    val title: String get() = o.value("title").orEmpty()
    val cover: String? get() = o.value("coverImageUrl")
    val moving: String? get() = o.value("focusGifUrl")
    val isPoster: Boolean get() = o.value("tileShape") == "POSTER"
    val isGrid: Boolean get() = o.value("layout") == "GRID"
    val hidesTitle: Boolean get() = (o["hideTitle"] as? JsonPrimitive)?.booleanOrNull ?: false

    /** TMDB's and Trakt's before the addons', as the released app has them. */
    val sources: List<Source>
        get() = o.objects("sources").mapIndexed { i, s -> Source("native-$i", s.value("title"), list(s)) } +
            o.objects("catalogSources").mapIndexed { i, s ->
                Source("catalog-$i", s.value("catalogId"), Kind.Catalogue(s.value("addonId").orEmpty(), s.value("type").orEmpty(), s.value("catalogId").orEmpty()))
            }

    companion object {
        /** Only one that can be used whole is taken. */
        fun of(j: JsonElement): SourceFolder? {
            val o = j as? JsonObject ?: return null
            val id = o["id"].string() ?: return null
            val shape = o["tileShape"].string()
            if (o["title"].string() == null || (shape != "LANDSCAPE" && shape != "POSTER")) return null
            val own = o.objects("catalogSources")
            val native = o.objects("sources")
            if (own.isEmpty() && native.isEmpty()) return null
            if (!own.all { s -> listOf("addonId", "type", "catalogId").all { s[it].string() != null } }) return null
            if (!native.all { s -> listOf("provider", "mediaType").all { s[it].string() != null } }) return null
            return SourceFolder(o, id)
        }

        private fun list(s: JsonObject): Kind = when (s.value("provider")) {
            "tmdb" -> when (s.value("tmdbSourceType")) {
                "COLLECTION" -> s.value("tmdbId")?.toIntOrNull()?.let { Kind.Films(it) } ?: Kind.Unknown
                "DISCOVER", "COMPANY" -> Kind.Tmdb(if (s.value("mediaType")?.lowercase() == "tv") "tv" else "movie", params(s))
                else -> Kind.Unknown
            }
            "trakt" -> s.value("traktListId")?.let { Kind.Trakt(it) } ?: Kind.Unknown
            else -> Kind.Unknown
        }

        /** The question TMDB is asked, without its page. */
        fun params(s: JsonObject): Map<String, String> {
            val out = LinkedHashMap<String, String>()
            s.value("sortBy")?.let { out["sort_by"] = it }
            for ((k, v) in (s["filters"] as? JsonObject).orEmpty()) {
                val value = (v as? JsonPrimitive)?.content?.takeIf { it != "null" } ?: continue
                val name = when (k) {
                    "year" -> if (s.value("mediaType") == "TV") "first_air_date_year" else "primary_release_year"
                    "voteCountGte" -> "vote_count.gte"
                    "voteAverageGte" -> "vote_average.gte"
                    else -> k.map { if (it in 'A'..'Z') "_${it.lowercaseChar()}" else it.toString() }.joinToString("")
                }
                out[name] = value
            }
            if (s.value("tmdbSourceType") == "COMPANY") s.value("tmdbId")?.let { out["with_companies"] = it }
            return out
        }
    }
}

data class SourceRow(val json: JsonObject, val id: String, val title: String, val folders: List<SourceFolder>) {
    /** Its row in the arrangement of Home. */
    val key: String get() = "source-$id"

    companion object {
        fun of(j: JsonElement): SourceRow? {
            val o = j as? JsonObject ?: return null
            val id = o["id"].string() ?: return null
            val title = o["title"].string() ?: return null
            val list = (o["folders"] as? JsonArray)?.takeIf { it.isNotEmpty() } ?: return null
            val folders = list.mapNotNull(SourceFolder::of)
            if (folders.size != list.size) return null
            return SourceRow(o, id, title, folders.distinctBy { it.id })
        }

        /** The rows in a file: one, or a list of them. Empty when none can be used. */
        fun read(text: String): List<SourceRow> {
            val j = runCatching { Json.parseToJsonElement(text) }.getOrNull() ?: return emptyList()
            return ((j as? JsonArray) ?: listOf(j)).mapNotNull(::of)
        }

        fun all(home: JsonObject?): List<SourceRow> = (home?.get("customSources") as? JsonArray).orEmpty().mapNotNull(::of).distinctBy { it.id }
    }
}

/** One catalogue by its addon. A file may name one the manifest leaves out: it is asked for all the same. */
fun catalogueOf(addons: List<JsonObject>, addon: String, type: String, id: String): AddonCatalogue? {
    val a = addons.firstOrNull { (it["manifest"] as? JsonObject)?.value("id") == addon } ?: return null
    val url = a.value("transportUrl") ?: return null
    return AddonCatalogue.of(listOf(a)).firstOrNull { it.type == type && it.catalogId == id }
        ?: AddonCatalogue(
            "$addon-$type-$id", addon, (a["manifest"] as? JsonObject)?.value("name") ?: addon, null, addonBase(url), type, id, id,
        )
}

/**
 * The titles of one of a folder's lists; null where its addon isn't installed. `addons` are their
 * descriptors; `trakt` reads one page of a Trakt list, by its path.
 */
fun Browsing.grid(
    s: SourceFolder.Source, addons: List<JsonObject>, client: CatalogueClient, trakt: suspend (path: String) -> List<Meta>,
): TitleGrid? {
    // The released app stops at the fortieth page.
    val last = 40
    return when (val l = s.list) {
        is SourceFolder.Kind.Catalogue -> catalogueOf(addons, l.addon, l.type, l.id)?.grid(client, gate = { allowed(it) })
        is SourceFolder.Kind.Tmdb -> if (!tmdb.hasKey) TitleGrid { _, _ -> throw BrowseFailure.NoKey }
        else TitleGrid { page, _ -> if (page > last) emptyList() else allowed(tmdb.discover(l.kind, l.params, page).cards()) }
        is SourceFolder.Kind.Films -> if (!tmdb.hasKey) TitleGrid { _, _ -> throw BrowseFailure.NoKey }
        else TitleGrid { page, _ ->
            if (page > 1) emptyList() else {
                val path = "collection/${l.series}"
                val parts = (tmdb.get(path)["parts"] as? JsonArray).orEmpty()
                allowed(tmdb.read(parts, path, { "movie" }, emptyMap(), "parts").cards())
            }
        }
        is SourceFolder.Kind.Trakt -> TitleGrid { page, _ ->
            if (page > last) emptyList()
            else allowed(trakt("/lists/${URLEncoder.encode(l.list, "UTF-8")}/items?page=$page&limit=20"))
        }
        SourceFolder.Kind.Unknown -> TitleGrid { _, _ -> emptyList() }
    }
}
