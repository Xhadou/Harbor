package app.harbor.core.titles

import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Where one title stands on the profile's trackers. The calls to the trackers themselves are the app's.

/** The numbers a title goes by there. */
data class TrackedIds(
    val imdb: String? = null,
    val tmdb: Int? = null,
    val mal: Int? = null,
    val aniList: Int? = null,
    val kitsu: Int? = null,
    val isMovie: Boolean,
    val isAnime: Boolean,
) {
    val trakt: JsonObject?
        get() = if (imdb == null && tmdb == null) null else buildJsonObject {
            imdb?.let { put("imdb", it) }
            tmdb?.let { put("tmdb", it) }
        }

    /** Simkl has an anime by its season, which MyAnimeList's number names; anything else by the show. */
    val simkl: JsonObject? get() = if (isAnime && mal != null) buildJsonObject { put("mal", mal) } else trakt
}

/** A title's numbers. An anime's come from the sites that match them. */
suspend fun trackedIds(m: Meta, anime: AnimeIds?): TrackedIds {
    val imdb = listOfNotNull(m.imdb_id, m.id).firstOrNull { it.startsWith("tt") }?.substringBefore(':')
    return TrackedIds(imdb, tmdbId(m.id)?.second?.toIntOrNull(), anime?.mal, anime?.aniList, anime?.kitsu, m.type == "movie", anime != null)
}
