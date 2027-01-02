package app.harbor.tv

const val POPULAR_FILMS = "Popular movies"
const val POPULAR_SHOWS = "Popular series"
internal const val YOUR_LIBRARY = "Your library"

/**
 * Home's rows under Continue Watching. `films` and `shows` are null where they couldn't be read:
 * the ones Home `had` stay then.
 */
internal fun homeRows(because: Row?, saved: List<Meta>, films: List<Meta>?, shows: List<Meta>?, had: List<Row>): List<Row> {
    fun popular(title: String, items: List<Meta>?) = if (items != null) Row(title, items) else had.firstOrNull { it.title == title }
    return listOfNotNull(because, Row(YOUR_LIBRARY, saved), popular(POPULAR_FILMS, films), popular(POPULAR_SHOWS, shows)).filter { it.items.isNotEmpty() }
}

/** The two popular rows dealt in turn, a film first. */
fun popularSlides(films: List<Meta>, shows: List<Meta>): List<Meta> =
    (0 until maxOf(films.size, shows.size)).flatMap { listOfNotNull(films.getOrNull(it), shows.getOrNull(it)) }

/** Whether the card in focus would go from under it: a change that came by itself waits until the focus is elsewhere. */
internal fun wouldLose(focused: String?, before: List<String>, after: List<String>): Boolean = focused != null && focused in before && focused !in after
