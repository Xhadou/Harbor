package app.harbor.core.library

import app.harbor.tv.Meta

/** What a search has found so far. The asking itself is app.harbor.tv's `search`. */
data class SearchResults(
    /** The first result, shown large: a film, a show or an anime. */
    val top: Meta? = null,
    val people: List<PersonHit> = emptyList(),
    val movies: List<Meta> = emptyList(),
    val shows: List<Meta> = emptyList(),
    val anime: List<AnimeHit> = emptyList(),
    /** A genre or a year to open instead. */
    val intent: SearchIntent? = null,
    /** Each installed addon that can be searched, in the installed order, from the start. */
    val addons: List<AddonAnswer> = emptyList(),
    /** TMDB should have been asked and didn't answer: nothing found is not the whole truth. */
    val tmdbUnavailable: Boolean = false,
) {
    data class AddonAnswer(val id: String, val name: String, val logo: String? = null, val state: State = State.pending, val titles: List<Meta> = emptyList()) {
        enum class State { pending, ok, empty, failed }
    }

    val isEmpty: Boolean
        get() = top == null && people.isEmpty() && movies.isEmpty() && shows.isEmpty() && anime.isEmpty() && addons.all { it.titles.isEmpty() }
}
