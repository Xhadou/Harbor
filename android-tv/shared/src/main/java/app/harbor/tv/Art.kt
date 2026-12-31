package app.harbor.tv

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * What was found for a title the library keeps by another catalog's id (`tmdb:…`, `kitsu:…`):
 * its IMDb id where it has one, else its own wide picture and logo. Without it such a title has
 * no backdrop behind the rows and no logo on its card.
 */
data class Art(val imdb: String?, val background: String?, val logo: String?)
val Arts = androidx.compose.runtime.mutableStateMapOf<String, Art>()

/** The id metahub draws backdrops and logos for (IMDb's): the id itself, or the one found for it. */
fun imdbOf(id: String): String? = id.substringBefore(':').takeIf { it.startsWith("tt") } ?: Arts[id]?.imdb

/** metahub's pictures by IMDb id: the wide backdrop, the poster and the transparent logo. */
fun backdropOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/background/large/$it/img" } ?: Arts[id]?.background
fun posterOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/poster/medium/$it/img" }
fun logoOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/logo/medium/$it/img" } ?: Arts[id]?.logo

private val openPictures = setOf(
    "images.metahub.space", "image.tmdb.org", "simkl.in", "media.kitsu.app", "media.kitsu.io", "s4.anilist.co", "cdn.myanimelist.net",
)

/**
 * The first of `pictures` that may be told to another app (the TV's launcher, the lock screen): one from a
 * place that asks for no key. An addon's own address can hold the key of whoever set it up.
 */
fun openPicture(vararg pictures: String?): String? = pictures.firstOrNull { p ->
    val url = p?.toHttpUrlOrNull()
    url != null && url.isHttps && url.host in openPictures && url.query == null && url.username.isEmpty() && url.password.isEmpty()
}
