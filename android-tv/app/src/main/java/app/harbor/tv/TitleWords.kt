package app.harbor.tv

/* What a card or a page says of a title, and which titles a hero shows. */

/** "1 h 12 min left" for a film part-way through. */
internal fun timeLeft(item: LibItem): String? {
    val st = item.state ?: return null
    if (st.duration <= 0 || st.timeOffset <= 0) return null
    val min = ((st.duration - st.timeOffset) / 60_000).toInt().coerceAtLeast(1)
    return if (min >= 60) "${min / 60} h ${min % 60} min left" else "$min min left"
}

/** "S2 · E8" for an episode in progress, from its video id ("tt…:2:8"). */
internal fun episodeLabel(item: LibItem): String? {
    val parts = item.state?.video_id?.split(':') ?: return null
    val s = parts.getOrNull(parts.size - 2)?.toIntOrNull() ?: return null
    val e = parts.lastOrNull()?.toIntOrNull() ?: return null
    return if (item.type == "series") "S$s · E$e" else null
}

/** "S2 · E8" from a video id ("tt…:2:8"; "kitsu:42:8" is season 1). */
internal fun seasonEpisode(id: String, videoId: String?): Pair<Int, Int>? {
    val rest = videoId?.removePrefix(id)?.removePrefix(":")?.split(':')?.mapNotNull { it.toIntOrNull() } ?: return null
    return when {
        rest.size >= 2 -> rest[rest.size - 2] to rest.last()
        rest.size == 1 -> 1 to rest[0]
        else -> null
    }
}

internal fun factsOf(m: Meta) = listOfNotNull(
    m.releaseInfo?.takeIf { it.isNotBlank() }, m.runtime?.takeIf { it.isNotBlank() },
    m.genres.take(2).joinToString(", ").ifBlank { null },
).joinToString("  ·  ")

/** The score a card's facts may show: MyAnimeList's or IMDb's. The anime catalog's is neither. */
internal fun listedScore(m: Meta) = m.imdbRating?.takeIf { it.isNotBlank() && !m.id.startsWith("kitsu:") }

/** A page features its first few titles, as the Mac's does (`MAX_SLIDES`). */
const val HERO_SLIDES = 8

/** Titles worth a slide: the hero is drawn from the backdrop, so a title without one is left out. */
fun heroSlides(metas: List<Meta>): List<Meta> = metas.filter { it.background != null }.take(HERO_SLIDES)
