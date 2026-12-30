package app.harbor.core.browse

import kotlinx.coroutines.CancellationException

/** The language a film or show was made in, for "Original" as the audio language (original-language.ts). */
class OriginalLanguage(
    private val hasKey: Boolean,
    /** TMDB's language of a title by `tmdb:` or IMDb id and its type; empty where it says none, null if not asked. */
    private val tmdbLanguage: suspend (id: String, type: String) -> String?,
    /** A subtitle language as the app writes it; null where it isn't a known one (`SubLang`). */
    private val normalize: (String) -> String?,
    private val fetch: Fetch = NetFetch,
) {
    /** Empty where nobody says, or where several are said; null where it couldn't be asked. */
    suspend fun of(id: String, type: String, imdb: String?): String? {
        val tt = if (id.startsWith("tt")) id.substringBefore(':') else imdb
        var asked = false
        if (hasKey && (id.startsWith("tmdb:") || tt != null)) {
            val l = tmdbLanguage(if (id.startsWith("tmdb:")) id else tt ?: id, type)
            if (l != null) {
                asked = true
                if (l.isNotEmpty()) return l
            }
        }
        if (tt == null || !tt.matches(Regex("tt\\d+"))) return if (asked) "" else null
        val l = wikidata(tt)
        if (l != null) {
            asked = true
            if (l.isNotEmpty()) return l
        }
        return if (asked) "" else null
    }

    private suspend fun wikidata(imdb: String): String? {
        val query = "SELECT ?iso1 ?iso3 ?langLabel WHERE { ?title wdt:P345 \"$imdb\" . ?title wdt:P364 ?lang . " +
            "OPTIONAL { ?lang wdt:P218 ?iso1 . } OPTIONAL { ?lang wdt:P220 ?iso3 . } " +
            "SERVICE wikibase:label { bd:serviceParam wikibase:language \"en,mul\" . } } LIMIT 10"
        val r = try {
            fetch.get(
                "https://query.wikidata.org/sparql?query=${formEncoded(query).replace("+", "%20")}&format=json",
                mapOf("Accept" to "application/sparql-results+json", "User-Agent" to "Harbor"),
            )
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return null
        }
        if (!r.ok) return null
        val rows = r.json?.obj()?.obj("results")?.arr("bindings") ?: return null
        val all = rows.mapNotNull { row ->
            val said = listOf("iso1", "iso3", "langLabel").firstNotNullOfOrNull { k -> row.obj()?.obj(k)?.str("value")?.takeIf { it.isNotEmpty() } }
            said?.let(normalize)
        }.toSet()
        return if (all.size == 1) all.first() else ""
    }
}
