package app.harbor.tv

import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/*
 * What an app whose title pages have models of their own asks of the model. Its own functions follow
 * the one title on top of its history; these are for any title and any number of episodes.
 */

/** A setting that is on or off, as Settings shows it: the Mac's default where the profile never chose. */
fun AppModel.flag(field: String): Boolean =
    settingOn(field, (MacDefaults.settings[field] as? JsonPrimitive)?.booleanOrNull ?: false)

/** Where Harbor's own service answers. */
val AppModel.harborService: String get() = HARBOR_SERVICE

private suspend fun arrives(write: suspend () -> Unit): Boolean =
    try { write(); true } catch (e: CancellationException) { throw e } catch (_: Exception) { false }

/**
 * Ticks or unticks episodes of a show, or with none a film, for `by`, whoever is on by the time it
 * is through. Each place that keeps the marks gets all of them in one write. False when none took them.
 *
 * The last step hands one of them to the model's own `setWatched`, which has what it shows follow.
 */
suspend fun AppModel.keepWatched(by: TvProfile, m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean {
    val film = m.type == "movie"
    if (!film && episodes.isEmpty()) return true
    val settings = profileSettings.read(by.syncId) ?: profiles.firstOrNull { it.isPrimary }?.let { profileSettings.read(it.syncId) }
    val key = vault.stremioKey(loginHolder(profiles, by.syncId))
        ?.takeIf { m.id.startsWith("tt") && !watchesApart(by, profiles, settings) }
    val card = continueWatching.firstOrNull { it._id == m.id }?.let { seasonEpisode(m.id, it.state?.video_id) }
    val lead = if (film) null else episodes.firstOrNull { it == card } ?: episodes.last()

    var sealed = false
    arrives {
        sealed = when {
            !film -> vault.recordEpisodes(by.syncId, m.id, episodes, on)
            on -> vault.recordWatched(by.syncId, m.id, null, null)
            else -> vault.recordUnwatched(by.syncId, m.id, null, null)
        }
        // The mark may be under the title's other id.
        val other = m.imdb_id?.takeIf { !on && it != m.id }
        if (sealed && other != null) {
            val marks = vault.watchedMarks(by.syncId)
            val there = episodes.filter { (s, e) -> "$other|$s|$e" in marks.episodes }
            if (film && other in marks.movies) vault.recordUnwatched(by.syncId, other, null, null)
            else if (there.isNotEmpty()) vault.recordEpisodes(by.syncId, other, there, false)
        }
    }
    suspend fun cloud(list: List<Pair<Int, Int>>): Boolean = key != null && arrives {
        if (film) Stremio.setMovieWatched(key, m.id, m.name, m.poster, on)
        else Stremio.setEpisodesWatched(key, m.id, m.name, m.poster, m.videos, list, on)
    }
    val here = { active?.syncId == by.syncId }
    // Sealed, the last step takes one of them to Stremio itself.
    val rest = if (sealed && here()) episodes.filter { it != lead } else episodes
    val wrote = (if (film) !sealed || !here() else rest.isNotEmpty()) && cloud(rest)
    if (!sealed && !wrote) return false
    if (publicMeta.session(by.syncId) != null && settings.bool("publicmetadbScrobbleEnabled") != false) {
        val told = if (here()) episodes.filter { it != lead } else episodes
        if (told.isNotEmpty() || film && !here()) viewModelScope.launch { publicMeta.mark(by.syncId, m.id, m.type, m.imdb_id, told, on) }
    }
    if (here()) setWatched(m.type, m.id, m.name, m.poster, lead?.first, lead?.second, on)
    else if (lead != null && lead !in rest) cloud(listOf(lead))
    return true
}

/**
 * What the profile that is on has seen of a title: a show's "season:episode" keys, or whether a film
 * was watched. Decided as the model does for the title on top: the profile's own mark first, then
 * Stremio's, then a place left past the chosen point.
 */
fun AppModel.watchedOf(m: Meta): Pair<Set<String>, Boolean> {
    val ids = idForms(listOfNotNull(m.id, m.imdb_id))
    val marks = active?.let { vault.watchedMarks(it.syncId) } ?: WatchedMarks(emptySet(), emptySet(), emptySet())
    val place = lastPlace(m.type, m.id, m.imdb_id)
    val state = place?.state
    val top = meta?.takeIf { it.id == m.id }
    if (m.type == "movie") return emptySet<String>() to (
        ids.any { it in marks.movies } || pastPoint(state, watchedPoint(m.id)) || top != null && movieWatched ||
            place?.from == null && state != null && (state.flaggedWatched > 0 || state.timesWatched > 0)
        )
    // A tracker's place says nothing of the ticks; the model knows them where the title is on top.
    val cloud = WatchedBits.decode(state?.watched, m.videos) ?: if (top != null) watchedEpisodes else emptySet()
    val past = place?.takeIf { pastPoint(it.state, watchedPoint(it._id)) }?.let { episodeOf(it, m.videos) }?.key
    return m.videos.map { it.key }.distinct().filter { key ->
        val at = key.replace(':', '|')
        val own = ids.firstNotNullOfOrNull { id -> if ("$id|$at" in marks.episodes) true else if ("$id|$at" in marks.unwatched) false else null }
        own ?: (key in cloud || key == past)
    }.toSet() to false
}

/** Where the profile left a title; one that is finished holds no place to go on from. */
fun AppModel.placeOf(m: Meta): LibItem? = lastPlace(m.type, m.id, m.imdb_id)?.let { i ->
    if (i.inProgress(watchedPoint(i._id))) i else i.copy(state = i.state?.copy(timeOffset = 0))
}
