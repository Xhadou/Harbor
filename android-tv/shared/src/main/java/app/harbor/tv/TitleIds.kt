package app.harbor.tv

import app.harbor.core.titles.aired

/*
 * One title goes by several ids: a row may open it by its TMDB id while the library keeps it by
 * its IMDb one. These find it by any of them, so a title left part-way resumes from wherever it
 * was opened.
 */

/** The ways the apps write these ids. */
internal fun idForms(of: List<String>): List<String> = of.flatMap { id ->
    val clean = id.replace(Regex("^(series|movie|tmdb):"), "")
    listOf(id, clean, "tmdb:$clean", "series:$clean", "movie:$clean")
}.distinct()

/**
 * The library's item for a title. The one kept by the id the title was opened by wins when it
 * holds a place; then the latest place kept under another of its ids. A film and a series may
 * share a TMDB number, so the kind has to agree.
 */
internal fun findItem(items: List<LibItem>, type: String, ids: List<String>): LibItem? {
    val forms = idForms(ids)
    val mine = items.filter { it._id in forms && (it.type == "movie") == (type == "movie") }
    val own = mine.firstOrNull { it._id == ids.firstOrNull() }
    val placed = mine.filter { (it.state?.timeOffset ?: 0) > 0 }
    return own?.takeIf { it in placed } ?: placed.maxByOrNull { it.mtimeMs } ?: own ?: mine.firstOrNull()
}

/** An anime entry numbers its own episodes, so another catalog's season and episode say nothing about it. */
private fun sharesNumbers(id: String) = id.startsWith("tt") || id.startsWith("tmdb:")

/** Whether Stremio's library may hold a title by this id: anime entries and local titles are the profile's alone. */
internal fun inCloud(id: String) = sharesNumbers(id)

/** Whether the place an item holds is in this video: a film has one, an episode goes by its id or its number. */
fun holdsPlaceIn(item: LibItem, title: String, videoId: String): Boolean {
    if (item.type == "movie") return true
    val saved = item.state?.video_id ?: return false
    if (saved == videoId) return true
    if (!sharesNumbers(item._id) || !sharesNumbers(title)) return false
    val at = seasonEpisode(item._id, saved)
    return at != null && at == episodeNumbers(videoId)
}

/** The same for an episode of a list: a place kept under the show's own number is in an anime entry's episode that aired there. */
fun holdsPlaceIn(item: LibItem, title: String, v: Video): Boolean {
    if (holdsPlaceIn(item, title, v.id)) return true
    val aired = v.aired ?: return false
    if (sharesNumbers(title) || !sharesNumbers(item._id)) return false
    return seasonEpisode(item._id, item.state?.video_id) == aired.season to aired.episode
}

/** The episode an item's saved place is in, of a show's list. */
internal fun episodeOf(item: LibItem, videos: List<Video>): Video? =
    videos.firstOrNull { it.id == item.state?.video_id } ?: videos.firstOrNull { holdsPlaceIn(item, it.id, it) }

/** Season and episode off the end of a video id, whichever id of the title it starts with. */
private fun episodeNumbers(videoId: String): Pair<Int, Int>? {
    val parts = videoId.split(':')
    if (parts.size < 3) return null
    return (parts[parts.size - 2].toIntOrNull() ?: return null) to (parts.last().toIntOrNull() ?: return null)
}

/**
 * The id a title is played, and its place kept, under. A TMDB id gives way to the IMDb one once
 * that is known: kept under both, one title would be two in Continue Watching.
 */
fun playId(opened: String, imdb: String?): String =
    if (opened.startsWith("tmdb:") && imdb?.startsWith("tt") == true) imdb.substringBefore(':') else opened
