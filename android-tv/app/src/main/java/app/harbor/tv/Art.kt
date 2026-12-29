package app.harbor.tv

/**
 * What was found for a title the library keeps by another catalog's id (`tmdb:…`, `kitsu:…`):
 * its IMDb id where it has one, else its own wide picture and logo. Without it such a title has
 * no backdrop behind the rows and no logo on its card.
 */
internal data class Art(val imdb: String?, val background: String?, val logo: String?)
internal val Arts = androidx.compose.runtime.mutableStateMapOf<String, Art>()

/** The id metahub draws backdrops and logos for (IMDb's): the id itself, or the one found for it. */
internal fun imdbOf(id: String): String? = id.substringBefore(':').takeIf { it.startsWith("tt") } ?: Arts[id]?.imdb

/** metahub's pictures by IMDb id: the wide backdrop and the transparent logo. */
internal fun backdropOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/background/large/$it/img" } ?: Arts[id]?.background
internal fun logoOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/logo/medium/$it/img" } ?: Arts[id]?.logo
