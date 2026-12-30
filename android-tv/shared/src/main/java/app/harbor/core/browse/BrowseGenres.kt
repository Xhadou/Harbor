package app.harbor.core.browse

/** TMDB's genres by the names the Mac shows, in its order. */
object Genres {
    data class Genre(val name: String, val id: Int)
    data class Decade(val label: String, val from: String, val to: String)
    data class Language(val code: String, val label: String, val adjective: String, val country: String?)

    val movie = listOf(
        Genre("Action", 28), Genre("Adventure", 12), Genre("Animation", 16), Genre("Comedy", 35), Genre("Crime", 80),
        Genre("Documentary", 99), Genre("Drama", 18), Genre("Family", 10751), Genre("Fantasy", 14), Genre("History", 36),
        Genre("Horror", 27), Genre("Music", 10402), Genre("Mystery", 9648), Genre("Romance", 10749), Genre("Sci-Fi", 878),
        Genre("Thriller", 53), Genre("War", 10752), Genre("Western", 37),
    )
    val tv = listOf(
        Genre("Action & Adventure", 10759), Genre("Animation", 16), Genre("Comedy", 35), Genre("Crime", 80), Genre("Documentary", 99),
        Genre("Drama", 18), Genre("Mystery", 9648), Genre("Sci-Fi & Fantasy", 10765), Genre("War", 10768),
    )

    /** A film's genre as TMDB files the shows of that kind; the genres it has none for are absent. */
    val movieToTv: Map<Int, Int> = mapOf(
        28 to 10759, 12 to 10759, 878 to 10765, 14 to 10765, 10752 to 10768, 16 to 16, 35 to 35, 80 to 80, 99 to 99, 18 to 18,
        10751 to 10751, 9648 to 9648, 37 to 37,
    )

    private val movieNames = movie.associate { it.id to it.name }
    private val tvNames = tv.associate { it.id to it.name }

    fun names(ids: List<Int>, kind: String): List<String> = ids.mapNotNull { if (kind == "movie") movieNames[it] else tvNames[it] }

    /** The film genre of that name; "Science Fiction" is TMDB's own word for one. */
    fun movieId(name: String): Int? = movie.firstOrNull { it.name == name }?.id ?: if (name == "Science Fiction") 878 else null
    fun tvId(name: String): Int? = tv.firstOrNull { it.name == name }?.id ?: movieId(name)?.let { movieToTv[it] }

    /** The same genre as films or shows call it, else Drama. */
    fun name(name: String, asKind: String): String {
        val there = if (asKind == "movie") movieNames else tvNames
        val id = if (asKind == "movie") {
            movieId(name) ?: tvId(name)?.let { mapOf(10759 to 28, 10765 to 878, 10768 to 10752)[it] ?: it }
        } else tvId(name)
        return id?.let { there[it] } ?: "Drama"
    }

    val decades = listOf(
        Decade("70s", "1970-01-01", "1979-12-31"), Decade("80s", "1980-01-01", "1989-12-31"), Decade("90s", "1990-01-01", "1999-12-31"),
        Decade("2000s", "2000-01-01", "2009-12-31"), Decade("2010s", "2010-01-01", "2019-12-31"),
    )

    /** "French" is France's. */
    fun country(of: String): String? = languages.firstOrNull { it.adjective == of }?.country

    val languages = listOf(
        Language("fr", "French Cinema", "French", "FR"),
        Language("ja", "Japanese Cinema", "Japanese", "JP"),
        Language("ko", "Korean Cinema", "Korean", "KR"),
        Language("es", "Spanish-Language", "Spanish-Language", null),
        Language("it", "Italian Cinema", "Italian", "IT"),
        Language("de", "German Cinema", "German", "DE"),
        Language("sv", "Swedish Cinema", "Swedish", "SE"),
        Language("da", "Danish Cinema", "Danish", "DK"),
        Language("zh", "Chinese Cinema", "Chinese", "CN"),
        Language("hi", "Indian Cinema", "Indian", "IN"),
        Language("pt", "Portuguese-Language", "Portuguese-Language", null),
        Language("ru", "Russian Cinema", "Russian", "RU"),
    )
}
