package app.harbor.core.titles

import app.harbor.tv.Video
import app.harbor.tv.isoMs

data class SeasonEpisode(val season: Int, val episode: Int)

/** By which other services know it; null for an anime's whose addon doesn't say. */
val Video.place: SeasonEpisode?
    get() {
        val s = imdbSeason
        val e = imdbEpisode
        if (s != null && e != null && s >= 0 && e >= 1) return SeasonEpisode(s, e)
        return if (listOf("kitsu:", "mal:", "anilist:").any(id::startsWith)) null else SeasonEpisode(season, episode)
    }

/**
 * The episodes that are out (lib/aired.ts, media-context-actions.ts): seasons from the first, in
 * order. One without a date counts when a later one is out, and all do when none has a date.
 */
fun releasedEpisodes(videos: List<Video>, now: Long): List<SeasonEpisode> {
    val all = videos.filter { it.season >= 1 && it.episode >= 1 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val dates = all.map { v -> v.released?.let(::isoMs)?.takeIf { it > 0 } }
    val last = dates.indexOfLast { it != null && it <= now }
    val none = dates.all { it == null }
    return all.indices.filter { i -> none || (dates[i]?.let { it <= now } ?: (i <= last)) }
        .map { SeasonEpisode(all[it].season, all[it].episode) }.distinct()
}
