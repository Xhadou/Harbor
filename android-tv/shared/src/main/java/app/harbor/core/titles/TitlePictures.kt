package app.harbor.core.titles

import kotlinx.serialization.json.JsonObject

/** Pictures to stand behind a title one after another, the ones without words first voted. */
suspend fun backdrops(tmdb: TmdbAsk, id: String): List<String> {
    val (kind, n) = tmdbId(id) ?: return emptyList()
    return tmdb.get("$kind/$n/images", mapOf("include_image_language" to "null")).objects("backdrops")
        .filter { (it["width"].int ?: 0) >= 1280 }.take(8).mapNotNull { o -> o["file_path"].content?.let { tmdbImage(it, "original") } }
}

/** Pictures for where a name stands on top: the best voted without lettering; empty where TMDB has none. */
data class Textless(val tall: String = "", val wide: String = "") {
    val isEmpty: Boolean get() = tall.isEmpty() && wide.isEmpty()

    companion object {
        /** From TMDB's list of a title's images. */
        fun from(images: JsonObject): Textless {
            fun best(list: String, least: Int) = images.objects(list)
                .filter { it["iso_639_1"].content == null && (it["width"].int ?: 0) >= least && it["file_path"].content != null }
                .sortedByDescending { it["vote_average"].num ?: 0.0 }.firstOrNull()?.get("file_path").content?.let { tmdbImage(it, "w1280") } ?: ""
            return Textless(best("posters", 780), best("backdrops", 1280))
        }
    }
}

/** Both from one question; null where TMDB couldn't be asked. */
suspend fun textless(tmdb: TmdbAsk, id: String, type: String): Textless? {
    if (!tmdb.hasKey) return null
    var at = tmdbId(id)?.let { "${it.first}/${it.second}" }
    if (at == null && id.startsWith("tt")) {
        val kind = if (type == "movie") "movie" else "tv"
        val found = tmdb.get("find/${id.substringBefore(':')}", mapOf("external_source" to "imdb_id")) ?: return null
        at = found.objects("${kind}_results").firstOrNull()?.get("id").int?.let { "$kind/$it" }
    }
    if (at == null) return Textless()
    return tmdb.get("$at/images", mapOf("include_image_language" to "null"))?.let { Textless.from(it) }
}

/** A film series', and the picture it usually has where there is none without lettering. */
suspend fun textless(tmdb: TmdbAsk, saga: Int): Textless? {
    val o = tmdb.get("collection/$saga", mapOf("append_to_response" to "images", "include_image_language" to "null")) ?: return null
    val wide = o["images"].obj?.let { Textless.from(it).wide }.orEmpty()
    return Textless(wide = wide.ifEmpty { o["backdrop_path"].content?.let { tmdbImage(it, "w1280") }.orEmpty() })
}
