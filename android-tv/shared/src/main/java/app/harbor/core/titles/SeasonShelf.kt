package app.harbor.core.titles

/** How a season looks on the shelf above an anime's episodes (tvdb-season-details.ts). */
data class SeasonLook(val poster: String? = null, /** Wide, for behind its words. */ val backdrop: String? = null)

/** What a season is about, and in which language that is said; null where nobody says. */
data class SeasonStory(val text: String, val language: String? = null) {
    companion object {
        fun of(text: String?, language: String? = null): SeasonStory? =
            text?.trim()?.ifEmpty { null }?.let { SeasonStory(it, language) }

        /** In the profile's language, else in English, else what comes without saying (selectSeasonSynopsis). */
        fun best(all: List<SeasonStory?>, language: String): SeasonStory? {
            val some = all.filterNotNull()
            for (l in listOf(language, "en")) some.firstOrNull { it.language == l }?.let { return it }
            return some.firstOrNull { it.language == null }
        }
    }
}

/** A season as TMDB lists it with the show. */
data class TmdbSeason(val number: Int, val name: String? = null, val overview: String? = null, val poster: String? = null, val aired: String? = null)
