package app.harbor.core.picker

import app.harbor.core.streams.StreamEpisode
import app.harbor.core.titles.aired
import app.harbor.tv.AnimeEntry
import app.harbor.tv.Meta
import app.harbor.tv.SkipEntry
import app.harbor.tv.SkipKnown
import app.harbor.tv.SkipPlace
import app.harbor.tv.animeId
import app.harbor.tv.seasonEpisode

/**
 * How Kitsu and IMDb know the episode that plays, looked up where the title doesn't say (SkipDesk.swift). Another
 * episode's times are worse than none: where two answers don't agree there is none.
 */
class SkipFinder(private val names: AnimeSourceNames) {
    /** [playId]: what the title is kept under. Nobody knows an addon's own title. */
    suspend fun find(m: Meta, playId: String, videoId: String): SkipKnown {
        val listing = animeId(playId)
        if (!listing && !playId.startsWith("tt") && !playId.startsWith("tmdb:")) return SkipKnown()
        val film = m.type == "movie"
        val v = if (film) null else m.videos.firstOrNull { it.id == videoId }
        val listed = if (film) null else v?.let { SeasonEpisode(it.season, it.episode) } ?: seasonEpisode(playId, videoId)?.let { SeasonEpisode(it.first, it.second) }
        val aired = v?.aired?.let { SeasonEpisode(it.season, it.episode) }
        val said = SkipPlace.of(m, playId, videoId)
        val own = SkipEntry.of(videoId)
        if (!listing) {
            val entry = own ?: listed?.let { shown(m, playId, it, aired) }
            return SkipKnown(said, entry, whole = film || entry != null || !isAnime(m.id, m.genres))
        }
        val kitsu = own?.kitsu?.toInt() ?: names.kitsu(playId)
        val episode = if (film || listed?.season == 0) null else AnimeEntry.of(videoId)?.episode ?: listed?.episode
        val entry = own ?: if (kitsu != null && episode != null) SkipEntry(kitsu.toLong(), episode) else null
        if (said != null) return SkipKnown(said, entry, whole = film || entry != null)
        val there = when {
            film -> kitsu?.let { names.imdb(it, null) }
            else -> entry?.let { names.imdb(it.kitsu.toInt(), it.episode) }
        }
        val imdb = m.imdb_id?.takeIf { it.startsWith("tt") }?.substringBefore(':')
        val place = there?.takeIf { (imdb == null || imdb == it.id) && (aired == null || aired == it.at) }?.let { SkipPlace(it.id, null, it.at?.season, it.at?.episode) }
        return SkipKnown(place, entry, whole = there != null)
    }

    /** The entry of a show's episode, by the show's IMDb number: a film may have the same one at TMDB. */
    private suspend fun shown(m: Meta, playId: String, listed: SeasonEpisode, aired: SeasonEpisode?): SkipEntry? {
        val show = listOf(playId, m.imdb_id).firstOrNull { it?.startsWith("tt") == true }?.substringBefore(':') ?: return null
        val known = isAnime(m.id, m.genres)
        if (!known && m.genres.isNotEmpty() && m.genres.none { "animation" in it.lowercase() }) return null
        val places = listOfNotNull(aired, listed).distinct()
        if (places.any { it.season < 1 }) return null
        val found = places.map { names.entry(show, m.imdb_id, StreamEpisode(it.season, it.episode), m.name, known) }
        return found.first()?.takeIf { sure -> found.all { it == null || it == sure } }?.let(SkipEntry::of)
    }
}
