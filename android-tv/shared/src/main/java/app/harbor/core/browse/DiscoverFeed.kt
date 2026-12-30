package app.harbor.core.browse

/** A film or show by its IMDb id, as TMDB lists it. */
suspend fun TmdbBrowse.byImdb(imdb: String, type: String): BrowseTitle? {
    val kind = if (type == "movie") "movie" else "tv"
    val found = get("find/${imdb.substringBefore(':')}", mapOf("external_source" to "imdb_id"))
    return found.arr("${kind}_results")?.firstOrNull()?.let { BrowseTitle.read(it, kind, options) }
}

/**
 * The Discover page: the day's rows, or Cinemeta's lists without a TMDB key. `store` keeps which rows were shown
 * lately, `picture` what the big picture was chosen from.
 */
fun Browsing.discover(store: KeyStore, profile: String, taste: Taste = Taste(), seen: SeenTitles = SeenTitles(), picture: FeaturedPool = FeaturedPool()): RowsLoader {
    if (isKid) return kids()
    val rows = if (tmdb.hasKey) DailyRows.today(clock, options, taste, store, profile) else emptyList()
    val picks = Chance.pick(listOf("Drama", "Comedy", "Action", "Crime", "Sci-Fi", "Thriller", "Horror", "Romance"), 5, clock.dailySeed)
    return RowsLoader(
        DailyRows.specs(rows, tmdb, taste, seen),
        RowRules(RowRules.Repeats.TopUp(16, listOf("critically_loved", "award_winning")), least = 1, most = Int.MAX_VALUE, fullPage = 1, mostPages = 10, leastPage = 4),
        fallback = listOf(cinemetaRow("cinemeta_movies", "Top Movies", "movie"), cinemetaRow("cinemeta_series", "Top Series", "series")) +
            picks.map { cinemetaRow("cinemeta_$it", "Top $it", "movie", it) },
        hero = { if (tmdb.hasKey) DailyRows.featured(tmdb, taste, seen, picture) { id, type -> tmdb.byImdb(id, type) } else emptyList() },
        fallbackHero = { shown(cinemeta.top("movie")).filter { it.background != null && !seen.has(it) && it.id !in seen.refused }.take(10) },
    )
}
