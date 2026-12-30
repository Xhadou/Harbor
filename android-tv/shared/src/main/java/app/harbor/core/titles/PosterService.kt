package app.harbor.core.titles

/**
 * Posters from a service that draws scores on them (lib/providers/rpdb.ts): RPDB with a key, Better
 * Posters, PostersPlus, or an address of one's own with {imdbId}, {tmdbId}, {type}, {lang} in it.
 */
data class PosterService(val key: String, val base: String, /** Empty leaves the labels' language to the service. */ val language: String = "") {
    class Ids(id: String, val series: Boolean, imdb: String? = null) {
        val imdb: String? = if (id.startsWith("tt")) id else imdb
        val tmdb: String? = Regex("tmdb:(?:(?:movie|tv):)?(\\d+)").matchEntire(id)?.groupValues?.get(1)
        val tvdb: String? = Regex("tvdb:(\\d+)").matchEntire(id)?.groupValues?.get(1)
        val kind: String get() = if (series) "series" else "movie"
    }

    /** Better Posters and most templates know a title by IMDb's id alone. */
    fun needsImdb(i: Ids): Boolean = i.imdb == null && poster(i) == null

    /** Null where the service has no address for this title. */
    fun poster(i: Ids): String? {
        val host = base.lowercase()
        if ("{" in base) return filled(i)
        if (base.isEmpty()) return rated("https://api.ratingposterdb.com", i)
        if ("ratingposterdb.com" in host) return rated(base, i)
        if ("btttr.cc" in host) return i.imdb?.let { lang("$base/poster/imdb/poster-default/$it.jpg") }
        if ("pictorium" in host) return null
        if ("postersplus" in host || "elfhosted" in host) {
            val imdb = i.imdb ?: return null
            val tmdb = i.tmdb ?: return null
            val root = if (host.endsWith("/poster")) base.dropLast(7) else base
            return lang("$root/poster?tmdb_id=$tmdb&imdb_id=$imdb&type=${i.kind}")
        }
        return rated(base, i)
    }

    private fun rated(root: String, i: Ids): String? {
        if (key.isEmpty()) return null
        val path = i.imdb?.let { "imdb/poster-default/$it" }
            ?: i.tmdb?.let { "tmdb/poster-default/${i.kind}-$it" }
            ?: i.tvdb?.let { "tvdb/poster-default/series-$it" }
        return path?.let { lang("$root/$key/$it.jpg?fallback=true") }
    }

    private fun filled(i: Ids): String? {
        var out = base
        val own = "{lang}" in out
        val tokens = listOf(
            "{shape}" to "poster", "{lang}" to language.ifBlank { null }, "{imdbId}" to i.imdb, "{imdb_id}" to i.imdb,
            "{tmdbId}" to i.tmdb, "{tmdb_id}" to i.tmdb, "{tmdb_id|imdb_id}" to (i.tmdb ?: i.imdb), "{type}" to i.kind,
            "{mediaType}" to i.kind, "{id}" to (i.imdb ?: i.tmdb?.let { "${i.kind}-$it" }),
        )
        for ((token, value) in tokens) if (token in out) out = out.replace(token, value ?: return null)
        val l = out.lowercase()
        val speaks = listOf("pictorium", "postersplus", "/api/poster/", "btttr.cc").any { it in l } ||
            ("/poster?" in l && ("?tmdb_id=" in l || "&tmdb_id=" in l))
        return if (!own && speaks) lang(out) else out
    }

    private fun lang(url: String): String {
        if (language.isEmpty()) return url
        val m = Regex("[?&]lang=[^&#]*", RegexOption.IGNORE_CASE).find(url)
        if (m != null) return url.replaceRange(m.range, "${m.value.first()}lang=$language")
        return "$url${if ("?" in url) "&" else "?"}lang=$language"
    }

    companion object {
        /** Null where neither a key nor an address is set. */
        fun of(key: String?, base: String?, language: String = ""): PosterService? {
            val k = key?.trim().orEmpty()
            val b = base?.trim().orEmpty().trimEnd('/')
            return if (k.isEmpty() && b.isEmpty()) null else PosterService(k, b, language)
        }
    }
}
